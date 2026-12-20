import AppKit
import WebKit
import XCTest
@testable import Search

/// "Some sites" grants as few patterns as reach the same addresses (#2066):
/// WebKit builds a copy of an extension's content scripts for every granted
/// pattern, so Augmented Steam's hundreds of Steam paths, each granted on
/// its own, made gigabytes. Fewer patterns, never more sites.
@available(macOS 15.4, *)
@MainActor
final class ExtensionSitePatternsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: addresses

    private static let hosts = [
        "example.com",
        "www.example.com",
        "news.example.com",
        "deep.news.example.com",
        "mail.example.com",
        "notexample.com",
        "example.com.evil.test",
        "other.test",
        "sub.other.test",
        "127.0.0.1",
        "localhost",
        "steampowered.com",
        "store.steampowered.com",
        "help.steampowered.com",
        "steamcommunity.com",
        "x.steamcommunity.com",
        "isthereanydeal.com",
        "api.isthereanydeal.com",
    ]
    private static let paths = [
        "/",
        "/a",
        "/a/",
        "/a/b",
        "/app/123",
        "/app/?x",
        "/news/x",
        "/inbox/1",
        "/?q=1",
        "/sub/9/",
    ]

    /// Every address tried: both web schemes, with and without a port.
    private static let urls: [URL] = {
        var out: [URL] = []
        for scheme in ["http", "https"] {
            for host in hosts {
                for port in ["", ":8080"] {
                    for path in paths {
                        out.append(URL(string: "\(scheme)://\(host)\(port)\(path)")!)
                    }
                }
            }
        }
        out.append(URL(string: "file:///tmp/example")!)
        out.append(URL(string: "ftp://example.com/a")!)
        return out
    }()

    private func reach(_ patterns: [WKWebExtension.MatchPattern]) -> [Bool] {
        Self.urls.map { url in patterns.contains { $0.matches(url) } }
    }

    private func assertSameReach(
        _ before: [WKWebExtension.MatchPattern],
        _ after: [WKWebExtension.MatchPattern],
        _ label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let was = reach(before), now = reach(after)
        for (index, url) in Self.urls.enumerated() where was[index] != now[index] {
            XCTFail(
                "\(label): \(url) was \(was[index]) now \(now[index]) — before \(before.map(\.string)), after \(after.map(\.string))",
                file: file,
                line: line
            )
        }
        XCTAssertLessThanOrEqual(after.count, Set(before.map(\.string)).count, label, file: file, line: line)
    }

    private func set(_ strings: [String]) -> Set<WKWebExtension.MatchPattern> {
        Set(strings.compactMap { try? WKWebExtension.MatchPattern(string: $0) })
    }

    /// What "Some sites" grants now, against what it granted before: every
    /// asked pattern narrowed to every named site, overlaps and all.
    private func someSites(
        _ asked: [String],
        _ hosts: [String]
    ) -> (before: [WKWebExtension.MatchPattern], after: [WKWebExtension.MatchPattern]) {
        let asked = set(asked)
        let before = hosts.flatMap { SiteAccess.narrowed(asked, on: $0, subdomains: true) }
        return (before, Extensions.fewest(before))
    }

    // MARK: (a) the same addresses

    private static let cases: [(String, [String], [String])] = [
        ("every site, a site and its subdomain named", ["<all_urls>"], ["example.com", "news.example.com"]),
        (
            "*.example.com and www.example.com",
            ["https://*.example.com/*", "https://www.example.com/*", "http://example.com/*"],
            ["example.com"]
        ),
        (
            "www named on its own",
            ["https://*.example.com/*", "https://www.example.com/*"],
            ["www.example.com", "example.com"]
        ),
        (
            "paths under a site",
            ["*://example.com/a/*", "*://example.com/*", "*://*.example.com/news/*"],
            ["example.com"]
        ),
        (
            "a bare host doesn't cover a wildcard's paths",
            ["https://example.com/*", "https://*.example.com/news/*"],
            ["example.com"]
        ),
        ("addresses and one-word hosts, ports aside", ["*://*/*"], ["127.0.0.1", "localhost", "example.com"]),
        (
            "narrower than the site",
            ["https://mail.example.com/inbox/*", "https://*.news.example.com/*", "https://other.test/a/*"],
            ["example.com", "other.test"]
        ),
        (
            "http and https kept apart",
            ["http://*/*", "https://example.com/*", "https://*/*"],
            ["example.com", "other.test"]
        ),
        ("scheme wildcard beside a scheme", ["*://*.example.com/*", "https://www.example.com/a/*"], ["example.com"]),
        ("unrelated site named", ["https://*.example.com/*"], ["other.test", "example.com"]),
        (
            "overlapping hosts named twice",
            ["*://*/*", "*://*.news.example.com/a/*"],
            ["news.example.com", "deep.news.example.com", "example.com"]
        ),
        (
            "steam",
            [
                "*://*.steampowered.com/*",
                "*://steamcommunity.com/*",
                "*://*.isthereanydeal.com/",
                "*://store.steampowered.com/app/*",
                "*://store.steampowered.com/app/?*",
                "*://store.steampowered.com/sub/*",
                "*://steamcommunity.com/id/*",
                "*://steamcommunity.com/profiles/*",
                "https://store.steampowered.com/*",
            ],
            ["steampowered.com", "steamcommunity.com", "isthereanydeal.com"]
        ),
    ]

    func testSomeSitesReachesExactlyWhatItDidBefore() {
        for (label, asked, hosts) in Self.cases {
            let (before, after) = someSites(asked, hosts)
            assertSameReach(before, after, label)
            // And one site at a time, without subdomains (a click).
            for host in hosts {
                let one = SiteAccess.narrowed(set(asked), on: host, subdomains: false)
                assertSameReach(
                    one,
                    SiteAccess.patterns(set(asked), on: host, subdomains: false),
                    "\(label), click on \(host)"
                )
            }
        }
    }

    /// Random sets from a vocabulary that mixes schemes, wildcards, nested
    /// hosts and paths: never one address gained or lost.
    func testFewestNeverChangesWhatIsReached() {
        let vocabulary = [
            "<all_urls>",
            "*://*/*",
            "https://*/*",
            "http://*/*",
            "*://*.example.com/*",
            "https://*.example.com/*",
            "https://example.com/*",
            "http://example.com/*",
            "https://www.example.com/*",
            "https://example.com/a/*",
            "https://*.example.com/a/*",
            "https://*.news.example.com/*",
            "https://news.example.com/*",
            "https://news.example.com/news/*",
            "*://*.example.com/news/*",
            "https://example.com/a/b",
            "https://example.com/",
            "https://*.example.com/",
            "*://127.0.0.1/*",
            "*://localhost/*",
            "https://other.test/*",
            "*://*.other.test/a/*",
            "https://example.com/app/?*",
            "https://example.com/app/*",
            "https://*.com/*",
        ]
        var generator = SystemRandomNumberGenerator()
        for round in 0..<400 {
            let picked = vocabulary.filter { _ in Int.random(in: 0..<4, using: &generator) == 0 }
            let patterns = picked.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
            assertSameReach(patterns, Extensions.fewest(patterns), "round \(round): \(picked)")
            let hosts = ["example.com", "news.example.com", "other.test", "127.0.0.1"]
                .filter { _ in Bool.random(using: &generator) }
            let (before, after) = someSites(picked, hosts)
            assertSameReach(before, after, "round \(round) on \(hosts): \(picked)")
        }
    }

    func testCoversComparesHostsWithTheirWildcard() throws {
        func pattern(_ text: String) throws -> WKWebExtension
            .MatchPattern {
            try WKWebExtension.MatchPattern(string: text)
        }
        XCTAssertTrue(Extensions.covers(
            try pattern("https://*.example.com/*"),
            try pattern("https://news.example.com/a/*")
        ))
        XCTAssertTrue(Extensions.covers(
            try pattern("https://*.example.com/*"),
            try pattern("https://*.news.example.com/*")
        ))
        XCTAssertTrue(Extensions.covers(try pattern("https://example.com/*"), try pattern("https://example.com/a/*")))
        XCTAssertFalse(
            Extensions.covers(try pattern("https://example.com/*"), try pattern("https://*.example.com/news/*")),
            "WebKit's own matches says yes, but it reaches news.example.com"
        )
        XCTAssertFalse(Extensions.covers(
            try pattern("https://*.example.com/*"),
            try pattern("https://notexample.com/*")
        ))
        XCTAssertTrue(Extensions.covers(try pattern("*://*.example.com/*"), try pattern("https://example.com/*")))
        XCTAssertTrue(Extensions.covers(try pattern("*://*.example.com/*"), try pattern("http://news.example.com/a/*")))
        XCTAssertTrue(Extensions.covers(try pattern("<all_urls>"), try pattern("https://example.com/a/*")))
        XCTAssertTrue(Extensions.covers(try pattern("<all_urls>"), try pattern("*://*/*")))
        XCTAssertFalse(Extensions.covers(try pattern("<all_urls>"), try pattern("file:///*")))
        XCTAssertFalse(Extensions.covers(try pattern("<all_urls>"), try pattern("ftp://example.com/*")))
        XCTAssertFalse(Extensions.covers(try pattern("*://*/*"), try pattern("file:///*")))
        XCTAssertFalse(Extensions.covers(try pattern("*://*/*"), try pattern("ftp://example.com/*")))
        XCTAssertFalse(Extensions.covers(try pattern("*://*/*"), try pattern("<all_urls>")))
        XCTAssertFalse(Extensions.covers(try pattern("https://example.com/a/*"), try pattern("https://example.com/*")))
        XCTAssertFalse(Extensions.covers(try pattern("https://*/*"), try pattern("<all_urls>")))
    }

    /// Every pair from an adversarial vocabulary (scheme wildcards, nested
    /// and look-alike hosts, case, addresses, globs with * in the middle,
    /// query-looking paths, files): where `covers` says yes, no address the
    /// inner pattern reaches is out of the outer one's reach.
    func testCoversNeverClaimsAnAddressItDoesntReach() {
        let hosts = [
            "*",
            "*.a.com",
            "a.com",
            "b.a.com",
            "*.b.a.com",
            "*.com",
            "ab.com",
            "a.com.b.com",
            "127.0.0.1",
            "localhost",
            "A.com",
        ]
        let paths = ["/*", "/", "/a", "/a*", "/*a", "/a/*", "/a?*", "/*a*", "/a*b", "/a?b"]
        var patterns = ["<all_urls>", "file:///*", "file:///a/*"]
            .compactMap { try? WKWebExtension.MatchPattern(string: $0) }
        for scheme in ["*", "http", "https"] {
            for host in hosts {
                for path in paths {
                    if let pattern = try? WKWebExtension
                        .MatchPattern(string: "\(scheme)://\(host)\(path)") {
                        patterns.append(pattern)
                    }
                }
            }
        }
        var urls: [URL] = []
        for scheme in ["http", "https", "ftp"] {
            for host in [
                "a.com",
                "b.a.com",
                "c.b.a.com",
                "ab.com",
                "a.com.b.com",
                "com",
                "127.0.0.1",
                "localhost",
                "evil.test",
            ] {
                for path in ["/", "/a", "/ab", "/a/b", "/ba", "/aab", "/a?b", "/xab", "/acb"] {
                    urls.append(URL(string: "\(scheme)://\(host)\(path)")!)
                }
            }
        }
        urls.append(URL(string: "file:///a/b")!)
        for outer in patterns {
            for inner in patterns where Extensions.covers(outer, inner) {
                for url in urls where inner.matches(url) && !outer.matches(url) {
                    XCTFail("\(outer.string) said to cover \(inner.string), but \(url) is only in the second")
                }
            }
        }
    }

    // MARK: security review (#2303)

    /// Soundness with every scheme WebKit knows for web content and then
    /// some: ws/wss/ftp/file patterns and addresses beside *:// and
    /// <all_urls>. `covers` saying yes must never mean an address only the
    /// covered pattern reaches.
    func testCoversIsSoundAcrossOtherSchemes() {
        var patterns = [
            "<all_urls>",
            "file:///*",
            "file://*/*",
            "ftp://*/*",
            "ftp://a.com/*",
            "ws://*/*",
            "wss://*/*",
            "ws://a.com/*",
            "wss://*.a.com/*",
        ].compactMap { try? WKWebExtension.MatchPattern(string: $0) }
        for scheme in ["*", "http", "https"] {
            for host in ["*", "a.com", "*.a.com"] {
                for path in ["/*", "/a/*"] {
                    if let pattern = try? WKWebExtension
                        .MatchPattern(string: "\(scheme)://\(host)\(path)") {
                        patterns.append(pattern)
                    }
                }
            }
        }
        var urls: [URL] = []
        for scheme in ["http", "https", "ws", "wss", "ftp"] {
            for host in ["a.com", "b.a.com", "evil.test"] {
                for path in ["/", "/a/b"] {
                    urls.append(URL(string: "\(scheme)://\(host)\(path)")!)
                }
            }
        }
        urls += ["file:///a/b", "file://a.com/a/b"].map { URL(string: $0)! }
        for outer in patterns {
            for inner in patterns where Extensions.covers(outer, inner) {
                for url in urls where inner.matches(url) && !outer.matches(url) {
                    XCTFail("\(outer.string) said to cover \(inner.string), but \(url) is only in the second")
                }
            }
        }
        // Never the other way: nothing narrower than <all_urls> covers it.
        for outer in patterns where outer.string != "<all_urls>" {
            XCTAssertFalse(
                Extensions.covers(outer, try! WKWebExtension.MatchPattern(string: "<all_urls>")),
                outer.string
            )
        }
    }

    /// `fewest` only ever leaves patterns out: what it returns was given to
    /// it, word for word, so <all_urls> (or *://) comes out only when it
    /// went in, and no scheme it wasn't asked for appears.
    func testFewestOnlyLeavesOut() {
        let vocabulary = [
            "<all_urls>",
            "*://*/*",
            "http://*/*",
            "https://*/*",
            "*://a.com/*",
            "http://a.com/*",
            "https://a.com/*",
            "https://a.com/x/*",
            "*://*.a.com/*",
            "ws://a.com/*",
            "wss://*/*",
            "ftp://a.com/*",
            "http://a.com/x/*",
        ]
        for round in 0..<600 {
            // Only those WebKit takes as patterns at all (it refuses ws:, wss:).
            let picked = vocabulary.filter { _ in Int.random(in: 0..<3) == 0 }
                .filter { (try? WKWebExtension.MatchPattern(string: $0)) != nil }
            let patterns = picked.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
            let out = Extensions.fewest(patterns).map(\.string)
            XCTAssertTrue(Set(out).isSubset(of: Set(picked)), "round \(round): \(picked) → \(out)")
            XCTAssertEqual(out.isEmpty, picked.isEmpty, "round \(round): \(picked) → \(out)")
            // ws/wss/ftp are never covered by web patterns: always kept.
            for kept in picked where ["ws", "wss", "ftp"].contains(where: { kept.hasPrefix($0 + "://") }) {
                XCTAssertTrue(out.contains(kept), "round \(round): \(kept) dropped from \(picked)")
            }
            assertSameReach(patterns, Extensions.fewest(patterns), "round \(round): \(picked)")
        }
    }

    /// "Some sites" and a click never hold <all_urls> or every host, however
    /// the manifest mixes it with *:// and named sites.
    func testSomeSitesNeverHoldsEveryWebsite() {
        let asked = set(["<all_urls>", "*://*/*", "http://*/*", "https://*/*", "*://*.a.com/*", "https://b.test/*"])
        for host in ["a.com", "news.a.com", "b.test", "localhost"] {
            for subdomains in [true, false] {
                for pattern in SiteAccess.patterns(asked, on: host, subdomains: subdomains) {
                    XCTAssertFalse(pattern.matchesAllURLs, "\(host): \(pattern.string)")
                    XCTAssertFalse(pattern.matchesAllHosts, "\(host): \(pattern.string)")
                }
            }
        }
        let some = Extensions
            .fewest(["a.com", "b.test"].flatMap { SiteAccess.narrowed(asked, on: $0, subdomains: true) })
        XCTAssertFalse(some.contains { $0.matchesAllURLs || $0.matchesAllHosts }, "\(some.map(\.string))")
        XCTAssertFalse(some.contains { $0.matches(URL(string: "https://evil.test/")!) }, "\(some.map(\.string))")
    }

    /// "All sites" with <all_urls> beside *://*/* and named sites: what
    /// WebKit ends up holding after `fence` reaches no file and no other
    /// extension's pages, and every website it did before.
    func testAllSitesWithAllURLsStillFencesFilesAndExtensions() async throws {
        let asked = ["<all_urls>", "*://*/*", "https://a.com/*", "http://*/*", "file:///*"]
        let (folder, ext) = try await fixture(hosts: asked, content: [["<all_urls>"]])
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = WKWebExtensionContext(for: ext)
        Extensions.grantSites(context)
        Extensions.fence(context)
        let held = Set(context.grantedPermissionMatchPatterns.keys.map(\.string))
        XCTAssertTrue(held.isSubset(of: ["<all_urls>", "*://*/*"]), "\(held)")
        XCTAssertFalse(context.hasAccess(to: URL(string: "file:///etc/hosts")!), "\(held)")
        XCTAssertFalse(context.hasAccess(to: URL(string: "\(Extensions.scheme)://abcdef/page.html")!), "\(held)")
        XCTAssertTrue(context.hasAccess(to: URL(string: "https://a.com/x")!))
        XCTAssertTrue(context.hasAccess(to: URL(string: "http://other.test/x")!))
    }

    /// permissions.request after a click: a grant through *:// (or
    /// <all_urls>) answers yes without asking only where WebKit itself
    /// already lets it in; a refused site, another scheme or another host
    /// is still asked.
    func testRequestCoveredByAWildcardSchemeAsksOnlyWhenNotReached() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-request-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest: [String: Any] = [
            "manifest_version": 3,
            "name": "Site request",
            "version": "1",
            "optional_host_permissions": ["*://*/*"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        defer { browser.closeAll() }
        let owner = Extensions.shared
        let was = owner.answerForTests
        owner.answerForTests = false
        defer { owner.answerForTests = was }

        func ask(
            _ grants: [String],
            denied: [String] = [],
            _ origin: String
        ) async throws -> (answer: Bool?, asked: Bool, reached: Bool, elsewhere: Bool) {
            let context = WKWebExtensionContext(for: ext)
            context.uniqueIdentifier = "siterequest\(UUID().uuidString.prefix(8).lowercased())"
            for grant in grants {
                context.setPermissionStatus(
                    .grantedExplicitly,
                    for: try WKWebExtension.MatchPattern(string: grant)
                )
            }
            for deny in denied {
                context.setPermissionStatus(
                    .deniedExplicitly,
                    for: try WKWebExtension.MatchPattern(string: deny)
                )
            }
            let reached = context.hasAccess(to: URL(string: origin.replacingOccurrences(of: "*", with: "x"))!)
            Extensions.clicked[context.uniqueIdentifier] = Date()
            defer { Extensions.clicked[context.uniqueIdentifier] = nil }
            let before = owner.asked.count
            let reply = try await ExtensionShims.answer(
                ["api": "permissions.afterClick", "args": [[String](), [origin]]],
                from: context,
                owner: owner
            ) as? [String: Any]
            // Whatever the answer, nothing is granted without a yes.
            let elsewhere = context.hasAccess(to: URL(string: "https://evil.test/")!)
            return (reply?["value"] as? Bool, owner.asked.count > before, reached, elsewhere)
        }

        // Reached through *://: yes, nothing asked.
        var r = try await ask(["*://a.com/*"], "https://a.com/*")
        XCTAssertEqual(r.answer, true)
        XCTAssertFalse(r.asked)
        XCTAssertTrue(r.reached)
        r = try await ask(["*://*.a.com/*"], "http://b.a.com/*")
        XCTAssertEqual(r.answer, true)
        XCTAssertFalse(r.asked)
        XCTAssertTrue(r.reached)
        // Refused outright, though *:// is held: asked (and the test says no).
        r = try await ask(["*://a.com/*"], denied: ["https://a.com/*"], "https://a.com/*")
        XCTAssertTrue(r.asked)
        XCTAssertEqual(r.answer, false)
        // Another scheme, host or a wider path: asked.
        r = try await ask(["http://a.com/*"], "https://a.com/*")
        XCTAssertTrue(r.asked)
        XCTAssertEqual(r.answer, false)
        r = try await ask(["*://a.com/*"], "https://b.a.com/*")
        XCTAssertTrue(r.asked)
        XCTAssertEqual(r.answer, false)
        r = try await ask(["*://a.com/x/*"], "https://a.com/*")
        XCTAssertTrue(r.asked)
        XCTAssertEqual(r.answer, false)
        // Every website, holding one: WebKit's own permissionStatus calls
        // *://*/* "granted implicitly" here (before #2303 too), so the
        // shim says yes without asking, but grants nothing: still no
        // other site.
        r = try await ask(["*://a.com/*"], "*://*/*")
        XCTAssertFalse(r.elsewhere)
    }

    // MARK: in WebKit

    private func fixture(
        hosts: [String],
        content: [[String]],
        script: String = "content.js"
    ) async throws -> (URL, WKWebExtension) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-patterns-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3,
            "name": "Site patterns",
            "version": "1",
            "host_permissions": hosts,
            "content_scripts": content.map { ["matches": $0, "js": [script]] },
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        try Data(
            "document.documentElement.dataset.injected = String(Number(document.documentElement.dataset.injected || 0) + 1);"
                .utf8
        )
        .write(to: folder.appendingPathComponent(script))
        return (folder, try await WKWebExtension(resourceBaseURL: folder))
    }

    /// Augmented Steam's shape: three host permissions, and one content
    /// script per Steam page, each listing its paths in their variants.
    private static let steamHosts = [
        "*://*.steampowered.com/*",
        "*://steamcommunity.com/*",
        "*://*.isthereanydeal.com/",
    ]
    private static let steamContent: [[String]] = {
        let store = [
            "app",
            "sub",
            "bundle",
            "agecheck",
            "wishlist",
            "cart",
            "search",
            "account",
            "points",
            "charts",
            "explore",
            "tag",
            "genre",
            "category",
            "publisher",
            "developer",
            "franchise",
            "curator",
            "sale",
            "news",
        ]
        let community = [
            "id",
            "profiles",
            "groups",
            "market",
            "app",
            "sharedfiles",
            "workshop",
            "tradeoffer",
            "stats",
            "games",
        ]
        func variants(_ base: String) -> [String] {
            ["\(base)/*", "\(base)?*", "\(base)/", "\(base)/?*"]
        }
        return store.map { variants("*://store.steampowered.com/\($0)") }
            + community.map { variants("*://steamcommunity.com/\($0)") }
            + [["*://store.steampowered.com/*", "*://steamcommunity.com/*"]]
    }()

    private func granted(_ context: WKWebExtensionContext) -> [WKWebExtension.MatchPattern] {
        Array(context.grantedPermissionMatchPatterns.keys)
    }

    /// (b) The reporter's case: far fewer patterns, the same addresses.
    func testSteamLikeExtensionOnSomeSitesGrantsAFewPatterns() async throws {
        let (folder, ext) = try await fixture(hosts: Self.steamHosts, content: Self.steamContent)
        defer { try? FileManager.default.removeItem(at: folder) }
        let access = SiteAccess(mode: .some, hosts: ["steampowered.com", "steamcommunity.com", "isthereanydeal.com"])

        let old = WKWebExtensionContext(for: ext)
        for host in access.hosts {
            for pattern in SiteAccess.narrowed(ext.allRequestedMatchPatterns, on: host, subdomains: true) {
                Extensions.grant(pattern, in: old)
            }
        }
        Extensions.fence(old)
        let new = WKWebExtensionContext(for: ext)
        Extensions.grantSites(new, as: access)
        Extensions.fence(new)

        let before = granted(old), after = granted(new)
        XCTAssertGreaterThan(before.count, 100, "\(before.count)")
        XCTAssertEqual(
            Set(after.map(\.string)),
            ["*://*.steampowered.com/*", "*://steamcommunity.com/*", "*://*.isthereanydeal.com/"]
        )
        assertSameReach(before, after, "steam-like")
        for url in Self.urls {
            XCTAssertEqual(new.hasAccess(to: url), old.hasAccess(to: url), url.absoluteString)
        }
        // As few as on "All sites".
        let all = WKWebExtensionContext(for: ext)
        Extensions.grantSites(all, as: SiteAccess())
        Extensions.fence(all)
        XCTAssertLessThanOrEqual(after.count, granted(all).count)
    }

    /// The table, through real contexts: WebKit's own access answers agree.
    func testSomeSitesContextsAnswerTheSame() async throws {
        for (label, asked, hosts) in Self.cases {
            let (folder, ext) = try await fixture(
                hosts: asked,
                content: [asked.filter { $0 != "<all_urls>" }.isEmpty ? ["<all_urls>"] : asked]
            )
            defer { try? FileManager.default.removeItem(at: folder) }
            let old = WKWebExtensionContext(for: ext)
            for host in hosts {
                for pattern in SiteAccess.narrowed(ext.allRequestedMatchPatterns, on: host, subdomains: true) {
                    Extensions.grant(pattern, in: old)
                }
            }
            Extensions.fence(old)
            let new = WKWebExtensionContext(for: ext)
            Extensions.grantSites(new, as: SiteAccess(mode: .some, hosts: hosts))
            Extensions.fence(new)
            XCTAssertLessThanOrEqual(
                new.grantedPermissionMatchPatterns.count,
                old.grantedPermissionMatchPatterns.count,
                label
            )
            for url in Self.urls {
                XCTAssertEqual(new.hasAccess(to: url), old.hasAccess(to: url), "\(label): \(url)")
            }
        }
    }

    /// "All sites" had the same shortcut with WebKit's host comparison: a
    /// bare host's /* counted as covering a wildcard's narrower path, and
    /// the wildcard's subdomains lost it.
    func testAllSitesKeepsAWildcardsNarrowerPath() async throws {
        let asked = ["https://example.com/*", "https://*.example.com/news/*"]
        let (folder, ext) = try await fixture(hosts: asked, content: [asked])
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = WKWebExtensionContext(for: ext)
        Extensions.grantSites(context)
        Extensions.fence(context)
        XCTAssertEqual(Set(granted(context).map(\.string)), Set(asked))
        XCTAssertTrue(context.hasAccess(to: URL(string: "https://news.example.com/news/1")!))
    }

    // MARK: copies

    private func load(_ web: WKWebView, _ url: URL) async throws {
        web.loadHTMLString("<html><body>fixture</body></html>", baseURL: url)
        for _ in 0..<100 {
            if !web.isLoading,
               (try? await web.evaluateJavaScript("document.readyState")) as? String == "complete" {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Why it matters: WebKit runs one copy of the scripts per granted
    /// pattern that meets the page's host. Granted the old way, a Steam
    /// page ran the same content script once per overlapping pattern.
    func testFewerPatternsMeanFewerScriptCopies() async throws {
        _ = NSApplication.shared
        let content = [Self.steamContent[0] + ["*://store.steampowered.com/*"]]
        let (folder, ext) = try await fixture(hosts: Self.steamHosts, content: content)
        defer { try? FileManager.default.removeItem(at: folder) }
        let access = SiteAccess(mode: .some, hosts: ["steampowered.com", "steamcommunity.com"])

        func runs(_ grant: (WKWebExtensionContext) -> Void, _ id: String) async throws -> (Int, Int) {
            let controller = WKWebExtensionController(configuration: .nonPersistent())
            let context = WKWebExtensionContext(for: ext)
            context.uniqueIdentifier = id
            grant(context)
            Extensions.fence(context)
            context.hasAccessToPrivateData = true
            try controller.load(context)
            defer { try? controller.unload(context) }
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.webExtensionController = controller
            let web = WKWebView(frame: .zero, configuration: config)
            try await load(web, URL(string: "https://store.steampowered.com/app/10/")!)
            let found = try await web
                .evaluateJavaScript("document.documentElement.dataset.injected || '0'") as? String ?? "0"
            return (Int(found) ?? 0, context.grantedPermissionMatchPatterns.count)
        }
        let (oldRuns, oldCount) = try await runs({ context in
            for host in access.hosts {
                for pattern in SiteAccess.narrowed(ext.allRequestedMatchPatterns, on: host, subdomains: true) {
                    Extensions.grant(pattern, in: context)
                }
            }
        }, "sitepatternsold")
        let (newRuns, newCount) = try await runs({ Extensions.grantSites($0, as: access) }, "sitepatternsnew")
        print(
            "site patterns (#2066): before \(oldCount) patterns, script ran \(oldRuns)x; after \(newCount) patterns, ran \(newRuns)x"
        )
        XCTAssertEqual(newRuns, 1, "one copy, run once")
        XCTAssertGreaterThan(oldRuns, newRuns, "granted the old way it ran \(oldRuns) times")
    }

    /// On "All sites", `<all_urls>`, `*://*/*`, `*://host/*` and paired
    /// `http://` + `https://` grants collapse redundant narrower patterns so
    /// WebKit does not duplicate content scripts per pattern (#2066).
    func testAllSitesCollapsesWebPatternsUnderAllURLsAndWildcardSchemes() async throws {
        let shops = (1...30).map { "https://shop\($0).example/*" } + (1...10).map { "http://shop\($0).example/*" }
        let starShops = (1...30).map { "*://shop\($0).example/*" }
        let steamPaths = (1...30).map { "https://store.steampowered.com/app\($0)/*" }

        let cases: [(String, [String], [[String]], Int)] = [
            ("<all_urls> with 40 shop patterns", ["<all_urls>"], [shops], 1),
            ("*://*/* with 40 shop patterns", ["*://*/*"], [shops], 1),
            ("http://*/* + https://*/* with 30 *:// shop patterns", ["http://*/*", "https://*/*"], [starShops], 2),
            ("*://*.steampowered.com/* with 30 https:// store paths", ["*://*.steampowered.com/*"], [steamPaths], 1),
        ]

        for (label, hosts, content, expectedCount) in cases {
            let (folder, ext) = try await fixture(hosts: hosts, content: content)
            defer { try? FileManager.default.removeItem(at: folder) }

            let raw = WKWebExtensionContext(for: ext)
            for pattern in ext.allRequestedMatchPatterns where !Extensions.withheld(pattern) {
                raw.setPermissionStatus(.grantedExplicitly, for: pattern)
            }
            Extensions.fence(raw)

            let compact = WKWebExtensionContext(for: ext)
            Extensions.grantSites(compact)
            Extensions.fence(compact)

            XCTAssertEqual(
                compact.grantedPermissionMatchPatterns.count,
                expectedCount,
                "\(label): got \(compact.grantedPermissionMatchPatterns.keys.map(\.string).sorted())"
            )
            for url in Self.urls {
                XCTAssertEqual(compact.hasAccess(to: url), raw.hasAccess(to: url), "\(label): \(url)")
            }
        }

        // Keeping `*://` when both `http://` and `https://` halves are also present must not cycle to empty.
        let triple = ["*://example.com/*", "http://example.com/*", "https://example.com/*"]
            .compactMap { try? WKWebExtension.MatchPattern(string: $0) }
        XCTAssertEqual(Extensions.fewest(triple).map(\.string), ["*://example.com/*"])
    }

    /// Mixed `*://` host permission with `https://` subpath content scripts on
    /// "All sites" previously granted every subpath and ran the script once per
    /// pattern; now it grants one pattern and runs once.
    func testAllSitesMixedSchemeWildcardRunsScriptOnce() async throws {
        _ = NSApplication.shared
        let paths = (1...15).map { ["https://store.steampowered.com/p\($0)/*"] }
            + [["https://store.steampowered.com/*"]]
        let (folder, ext) = try await fixture(hosts: ["*://*.steampowered.com/*"], content: paths)
        defer { try? FileManager.default.removeItem(at: folder) }

        let controller = WKWebExtensionController(configuration: .nonPersistent())
        let context = WKWebExtensionContext(for: ext)
        context.uniqueIdentifier = "allsites-mixed-\(UUID().uuidString.prefix(8))"
        Extensions.grantSites(context)
        Extensions.fence(context)
        context.hasAccessToPrivateData = true
        try controller.load(context)
        defer { try? controller.unload(context) }

        XCTAssertEqual(context.grantedPermissionMatchPatterns.keys.map(\.string), ["*://*.steampowered.com/*"])

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.webExtensionController = controller
        let web = WKWebView(frame: .zero, configuration: config)
        try await load(web, URL(string: "https://store.steampowered.com/app/10/")!)
        let runs = try await web.evaluateJavaScript("document.documentElement.dataset.injected || '0'") as? String ?? "0"
        XCTAssertEqual(runs, "1")
    }
}
