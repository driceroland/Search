import XCTest
@testable import Search

/// A declarativeNetRequest redirect to an extension's own page (Norma's
/// block page): the target WebKit hands over, and who may go there.
final class ExtensionRuleRedirectTests: XCTestCase {
    private let base = "chrome-extension://offmcbeojiklcpoccgcjapoofafkhjje"
    private let manifest: [String: Any] = [
        "manifest_version": 3,
        "web_accessible_resources": [["resources": ["blocked.html"], "matches": ["<all_urls>"]]],
    ]

    func testEscapedFragmentAndQueryComeBackAsChromeReadsThem() {
        func target(_ path: String) -> String {
            ExtensionRedirectPolicy.ruleTarget(URL(string: base + path)!)
                .absoluteString
        }
        XCTAssertEqual(target("/blocked.html%23instagram.com"), base + "/blocked.html#instagram.com")
        XCTAssertEqual(target("/blocked.html%3Fsite=x%23top"), base + "/blocked.html?site=x#top")
        XCTAssertEqual(target("/blocked.html%23a%3Fb"), base + "/blocked.html#a%3Fb")
        XCTAssertEqual(target("/blocked.html"), base + "/blocked.html")
        // Already a query or fragment: left alone.
        XCTAssertEqual(target("/blocked.html?x=%23"), base + "/blocked.html?x=%23")
    }

    func testRuleRedirectReachesOnlyExposedFiles() {
        let blocked = ExtensionRedirectPolicy.ruleTarget(URL(string: base + "/blocked.html%23instagram.com")!)
        let https = URL(string: "https://www.instagram.com/")!
        let http = URL(string: "http://example.com/")!
        XCTAssertTrue(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: https,
            manifest: manifest,
            fromRule: true
        ))
        XCTAssertTrue(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: http,
            manifest: manifest,
            fromRule: true
        ))
        // A site's own return to an extension page stays HTTPS only.
        XCTAssertFalse(ExtensionRedirectPolicy.allows(target: blocked, sourceOrigin: http, manifest: manifest))
        // A file the extension doesn't expose, or a way out of its folder.
        for path in ["/options.html", "/blocked.html%2F..%2Fsecret.html", "/../blocked.html"] {
            let other = ExtensionRedirectPolicy.ruleTarget(URL(string: base + path)!)
            XCTAssertFalse(
                ExtensionRedirectPolicy.allows(target: other, sourceOrigin: https, manifest: manifest, fromRule: true),
                path
            )
        }
        // Exposed to https sites only: not to an http one, even by a rule.
        let httpsOnly: [String: Any] = [
            "manifest_version": 3,
            "web_accessible_resources": [["resources": ["blocked.html"], "matches": ["https://*/*"]]],
        ]
        XCTAssertTrue(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: https,
            manifest: httpsOnly,
            fromRule: true
        ))
        XCTAssertFalse(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: http,
            manifest: httpsOnly,
            fromRule: true
        ))
    }

    /// The scheme of a web_accessible_resources origin is matched as
    /// written: an http pattern never lets an https site's own return in,
    /// and "*" covers both for a rule's redirect.
    func testOriginSchemesMatchAsWritten() {
        let blocked = URL(string: base + "/blocked.html")!
        let https = URL(string: "https://example.com/")!
        let http = URL(string: "http://example.com/")!
        func exposed(_ match: String) -> [String: Any] {
            ["manifest_version": 3, "web_accessible_resources": [["resources": ["blocked.html"], "matches": [match]]]]
        }
        XCTAssertFalse(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: https,
            manifest: exposed("http://example.com/*")
        ))
        XCTAssertFalse(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: https,
            manifest: exposed("http://example.com/*"),
            fromRule: true
        ))
        XCTAssertTrue(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: http,
            manifest: exposed("http://example.com/*"),
            fromRule: true
        ))
        XCTAssertTrue(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: http,
            manifest: exposed("*://example.com/*"),
            fromRule: true
        ))
        XCTAssertFalse(ExtensionRedirectPolicy.allows(
            target: blocked,
            sourceOrigin: http,
            manifest: exposed("*://example.com/*")
        ))
        // Never a file: or other scheme as the site.
        for odd in ["file:///etc/", "data:text/html,x", "javascript:x"] {
            XCTAssertFalse(
                ExtensionRedirectPolicy
                    .allows(
                        target: blocked,
                        sourceOrigin: URL(string: odd)!,
                        manifest: exposed("<all_urls>"),
                        fromRule: true
                    ),
                odd
            )
        }
        // Only an extension page is a target.
        for odd in [
            "javascript:alert(1)",
            "data:text/html,x",
            "file:///etc/hosts",
            "https://example.com/blocked.html",
        ] {
            XCTAssertFalse(
                ExtensionRedirectPolicy
                    .allows(
                        target: URL(string: odd)!,
                        sourceOrigin: https,
                        manifest: exposed("<all_urls>"),
                        fromRule: true
                    ),
                odd
            )
        }
    }

    /// A file exposed with a dynamic URL (uBlock Origin Lite's
    /// strictblock.html): a site's own return never reaches it, the
    /// extension's own rule does, as in Chrome (#709).
    func testDynamicURLFilesOnlyByARule() {
        let page = URL(string: base + "/strictblock.html")!
        let https = URL(string: "https://example.com/")!
        let dynamic: [String: Any] = [
            "manifest_version": 3,
            "web_accessible_resources": [[
                "resources": ["/strictblock.html"],
                "matches": ["<all_urls>"],
                "use_dynamic_url": true,
            ]],
        ]
        XCTAssertFalse(ExtensionRedirectPolicy.allows(target: page, sourceOrigin: https, manifest: dynamic))
        XCTAssertTrue(ExtensionRedirectPolicy.allows(
            target: page,
            sourceOrigin: https,
            manifest: dynamic,
            fromRule: true
        ))
        // Still only the file it names, and never an odd value.
        XCTAssertFalse(ExtensionRedirectPolicy.allows(
            target: URL(string: base + "/options.html")!,
            sourceOrigin: https,
            manifest: dynamic,
            fromRule: true
        ))
        let odd: [String: Any] = [
            "manifest_version": 3,
            "web_accessible_resources": [[
                "resources": ["/strictblock.html"],
                "matches": ["<all_urls>"],
                "use_dynamic_url": "yes",
            ]],
        ]
        XCTAssertFalse(ExtensionRedirectPolicy.allows(target: page, sourceOrigin: https, manifest: odd, fromRule: true))
    }
}

/// Request rules WebKit would carry out beyond the sites they name
/// (ExtensionShims.misreadByWebKit, #709).
@available(macOS 15.4, *)
final class ExtensionMisreadRulesTests: XCTestCase {
    private func rule(_ type: String, _ condition: [String: Any]) -> [String: Any] {
        ["id": 1, "action": ["type": type], "condition": condition]
    }

    func testPatternBesideSitesIsMisreadOnlyForRedirectsAndHeaders() {
        let strict: [String: Any] = [
            "regexFilter": "^https?://.*",
            "requestDomains": ["bad.example"],
            "resourceTypes": ["main_frame"],
        ]
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule("redirect", strict)))
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule("modifyHeaders", strict)))
        // Blocks and allows: left as WebKit reads them, as before.
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("block", strict)))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("allow", strict)))
        // Norma's shape (sites, no pattern) and a precise pattern: kept.
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            ["requestDomains": ["instagram.com"], "resourceTypes": ["main_frame"]]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            ["regexFilter": "^https?://bad\\.example/", "resourceTypes": ["main_frame"]]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            ["urlFilter": "||bad.example^", "requestDomains": ["bad.example"]]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(["id": 2]))
    }

    /// uBlock Origin Lite's block of a site's own bundles when it answers
    /// with an anti-adblock header: WebKit drops the header and took every
    /// `.bundle.js`, GitLab's included.
    func testRuleOnResponseHeadersIsMisreadWhateverItDoes() {
        let bundles: [String: Any] = [
            "urlFilter": ".bundle.js|",
            "domainType": "firstParty",
            "resourceTypes": ["script"],
            "responseHeaders": [["header": "x-aabc-fp-host", "values": ["*.*.*"]]],
        ]
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule("block", bundles)))
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule(
            "allow",
            ["urlFilter": "||a.example^", "excludedResponseHeaders": [["header": "x-a"]]]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "block",
            ["urlFilter": ".bundle.js|", "domainType": "firstParty"]
        )))
    }

    /// uBlock Origin Lite's Spotify audio-ad rules: in WebKit the song
    /// itself loads as `media` from those paths (HLS for FairPlay), and every
    /// segment went to its second of silence (#1892).
    func testSpotifyOwnAudioAsMediaIsMisread() {
        let noop: [String: Any] = [
            "id": 4104,
            "priority": 19,
            "action": [
                "type": "redirect",
                "redirect": ["extensionPath": "/web_accessible_resources/noop-1s.mp4"],
            ],
            "condition": [
                "initiatorDomains": ["open.spotify.com"],
                "resourceTypes": ["media"],
                "urlFilter": "||scdn.co/audio/",
            ],
        ]
        XCTAssertTrue(ExtensionShims.misreadByWebKit(noop))
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            [
                "initiatorDomains": ["open.spotify.com"],
                "resourceTypes": ["media"],
                "urlFilter": "||spotifycdn.com/audio/",
            ]
        )))
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule(
            "block",
            ["initiatorDomains": ["spotify.com"], "resourceTypes": ["media"], "urlFilter": "||akamaized.net/audio/"]
        )))
        // Its rules on ad servers and ad paths, and the same path elsewhere
        // or for other kinds of request: kept.
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            [
                "initiatorDomains": ["open.spotify.com"],
                "requestDomains": ["2mdn.net", "adstudio-assets.scdn.co"],
                "resourceTypes": ["media"],
            ]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            ["initiatorDomains": ["open.spotify.com"], "resourceTypes": ["media"], "urlFilter": "||scdn.co/mp3-ad/"]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            ["initiatorDomains": ["polsatsport.pl"], "resourceTypes": ["media"], "urlFilter": "||cdn.example/audio/"]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "block",
            [
                "initiatorDomains": ["open.spotify.com"],
                "resourceTypes": ["media", "xmlhttprequest"],
                "urlFilter": "||scdn.co/audio/",
            ]
        )))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "block",
            ["urlFilter": "||spotify.com/gabo-receiver-service/v3/events"]
        )))
    }

    /// Security review notes: exact names only, every listed site Spotify's,
    /// and only redirects and blocks.
    func testOwnAudioMatchesSpotifyNamesExactly() {
        let audio: [String: Any] = ["resourceTypes": ["media"], "urlFilter": "||scdn.co/audio/"]
        func on(_ sites: [String]) -> [String: Any] {
            audio.merging(["initiatorDomains": sites]) { $1 }
        }
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("redirect", on(["evil-open.spotify.com"]))))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("redirect", on(["notspotify.com"]))))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("redirect", on(["sub.open.spotify.com"]))))
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule("redirect", on(["spotify.com", "open.spotify.com"]))))
    }

    func testOwnAudioNeedsEverySiteToBeSpotify() {
        let mixed: [String: Any] = [
            "initiatorDomains": ["open.spotify.com", "deezer.com"],
            "resourceTypes": ["media"],
            "urlFilter": "||scdn.co/audio/",
        ]
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("redirect", mixed)))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule(
            "redirect",
            ["initiatorDomains": [String](), "resourceTypes": ["media"], "urlFilter": "/audio/"]
        )))
    }

    func testOwnAudioKeepsAllows() {
        let audio: [String: Any] = [
            "initiatorDomains": ["open.spotify.com"],
            "resourceTypes": ["media"],
            "urlFilter": "||scdn.co/audio/",
        ]
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("allow", audio)))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("allowAllRequests", audio)))
        XCTAssertFalse(ExtensionShims.misreadByWebKit(rule("modifyHeaders", audio)))
        XCTAssertTrue(ExtensionShims.misreadByWebKit(rule("block", audio)))
    }

    func testRulesetWithSpotifyAudioRulesIsRead() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-misread-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rules: [[String: Any]] = [
            [
                "id": 1,
                "action": ["type": "redirect", "redirect": ["extensionPath": "/noop-1s.mp4"]],
                "condition": [
                    "initiatorDomains": ["open.spotify.com"],
                    "resourceTypes": ["media"],
                    "urlFilter": "||scdn.co/audio/",
                ],
            ],
            [
                "id": 2,
                "action": ["type": "block"],
                "condition": ["urlFilter": "||spotify.com/gabo-receiver-service/v3/events"],
            ],
        ]
        try JSONSerialization.data(withJSONObject: rules).write(to: folder.appendingPathComponent("a.json"))
        let manifest: [String: Any] = ["declarative_net_request": ["rule_resources": [[
            "id": "a",
            "enabled": true,
            "path": "a.json",
        ]]]]
        ExtensionShims.dropMisreadRules(manifest, in: folder)
        let a = try XCTUnwrap(
            JSONSerialization
                .jsonObject(with: Data(contentsOf: folder.appendingPathComponent("a.json"))) as? [[String: Any]]
        )
        XCTAssertEqual(a.compactMap { $0["id"] as? Int }, [2])
    }

    func testRulesetsLoseOnlyMisreadRules() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-misread-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rules: [[String: Any]] = [
            [
                "id": 1,
                "action": ["type": "redirect", "redirect": ["extensionPath": "/strictblock.html"]],
                "condition": [
                    "regexFilter": "^https?://.*",
                    "requestDomains": ["bad.example"],
                    "resourceTypes": ["main_frame"],
                ],
            ],
            ["id": 2, "action": ["type": "block"], "condition": ["urlFilter": "||ads.example^"]],
        ]
        let clean: [[String: Any]] = [["id": 3, "action": ["type": "block"], "condition": ["urlFilter": "/ad.js"]]]
        try JSONSerialization.data(withJSONObject: rules).write(to: folder.appendingPathComponent("a.json"))
        let untouched = try JSONSerialization.data(withJSONObject: clean)
        try untouched.write(to: folder.appendingPathComponent("b.json"))
        let manifest: [String: Any] = ["declarative_net_request": ["rule_resources": [
            ["id": "a", "enabled": true, "path": "a.json"],
            ["id": "b", "enabled": true, "path": "/b.json"],
            ["id": "c", "enabled": true, "path": "../outside.json"],
        ]]]
        ExtensionShims.dropMisreadRules(manifest, in: folder)
        let a = try XCTUnwrap(
            JSONSerialization
                .jsonObject(with: Data(contentsOf: folder.appendingPathComponent("a.json"))) as? [[String: Any]]
        )
        XCTAssertEqual(a.compactMap { $0["id"] as? Int }, [2])
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("b.json")), untouched)
        // Again: nothing more to take out.
        ExtensionShims.dropMisreadRules(manifest, in: folder)
        let again = try XCTUnwrap(
            JSONSerialization
                .jsonObject(with: Data(contentsOf: folder.appendingPathComponent("a.json"))) as? [[String: Any]]
        )
        XCTAssertEqual(again.count, 1)
    }

    func testRulesetWithOnlyHeaderRulesIsRead() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-misread-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rules: [[String: Any]] = [
            ["id": 1, "action": ["type": "block"], "condition": [
                "urlFilter": ".bundle.js|",
                "responseHeaders": [["header": "x-aabc-fp-host", "values": ["*.*.*"]]],
            ]],
            ["id": 2, "action": ["type": "block"], "condition": ["urlFilter": "||ads.example^"]],
        ]
        try JSONSerialization.data(withJSONObject: rules).write(to: folder.appendingPathComponent("a.json"))
        let manifest: [String: Any] = ["declarative_net_request": ["rule_resources": [[
            "id": "a",
            "enabled": true,
            "path": "a.json",
        ]]]]
        ExtensionShims.dropMisreadRules(manifest, in: folder)
        let a = try XCTUnwrap(
            JSONSerialization
                .jsonObject(with: Data(contentsOf: folder.appendingPathComponent("a.json"))) as? [[String: Any]]
        )
        XCTAssertEqual(a.compactMap { $0["id"] as? Int }, [2])
    }
}
