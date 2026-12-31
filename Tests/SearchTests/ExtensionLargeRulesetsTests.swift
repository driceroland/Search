import XCTest
@testable import Search

/// Rulesets that come to more rules than WebKit takes, cut until they fit
/// (ExtensionShims.fitRules). Every site here is made up.
@available(macOS 15.4, *)
@MainActor
final class ExtensionLargeRulesetsTests: XCTestCase {
    private func block(_ id: Int, _ condition: [String: Any]) -> [String: Any] {
        ["id": id, "action": ["type": "block"], "condition": condition]
    }

    private func sites(_ count: Int, _ ending: String) -> [String] { (0..<count).map { "h\($0).\(ending)" } }

    private func folder(_ lists: [String: [[String: Any]]], off: Set<String> = []) throws -> (URL, [String: Any]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("search-large-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        for (name, rules) in lists {
            try JSONSerialization.data(withJSONObject: rules).write(to: folder.appendingPathComponent("\(name).json"))
        }
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Large", "version": "1.0",
            "declarative_net_request": ["rule_resources": lists.keys.sorted().map { ["id": $0, "enabled": !off.contains($0), "path": "/\($0).json"] }],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        return (folder, manifest)
    }

    private func bytes(_ name: String, in folder: URL) throws -> Data { try Data(contentsOf: folder.appendingPathComponent("\(name).json")) }

    private func rules(_ name: String, in folder: URL) throws -> [Int: [String: Any]] {
        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes(name, in: folder)) as? [[String: Any]])
        return Dictionary(uniqueKeysWithValues: rules.map { ($0["id"] as? Int ?? 0, $0) })
    }

    private func requestDomains(_ rule: [String: Any]?) -> [String] {
        (rule?["condition"] as? [String: Any])?["requestDomains"] as? [String] ?? []
    }

    /// 160,006 rules in WebKit: too many.
    private var large: [String: [[String: Any]]] {
        ["ads": [
            block(1, ["requestDomains": sites(100_000, "example")]),
            block(2, ["requestDomains": sites(40_000, "deep.example")]),
            block(3, ["urlFilter": "/ad.js"]),
            ["id": 4, "action": ["type": "allow"], "condition": ["requestDomains": ["h1.example", "h2.example"]]],
            block(5, ["requestDomains": ["h1.example"], "initiatorDomains": ["shop.example"]]),
            block(6, ["regexFilter": "^https:\\/\\/[a-z]+\\.example\\/[0-9]+\\.js$", "requestDomains": ["example"]]),
            block(7, ["regexFilter": "\\/[0-9]+\\.js$", "requestDomains": ["listed.example"]]),
        ], "images": [
            block(1, ["requestDomains": sites(20_000, "example"), "resourceTypes": ["image"]]),
        ]]
    }

    func testCutToFitNarrowestSitesFirst() throws {
        let (folder, manifest) = try folder(large)
        // 160,006 in all, 130,000 kept.
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 30_006)
        let ads = try rules("ads", in: folder), images = try rules("images", in: folder)
        XCTAssertEqual((Array(ads.values) + Array(images.values)).reduce(0) { $0 + ExtensionShims.cost($1) }, ExtensionShims.ruleRoom)
        XCTAssertTrue(images.isEmpty, "sites blocked for images only go first, and a rule left with none goes with them")
        XCTAssertEqual(requestDomains(ads[2]).count, 29_995, "then the longest names")
        XCTAssertEqual(requestDomains(ads[1]).count, 100_000, "the short ones stay")
        XCTAssertNil(ads[7], "a pattern WebKit would block on every site goes")
        for id in [3, 4, 5, 6] {
            let was = try XCTUnwrap(large["ads"]?.first { $0["id"] as? Int == id })
            XCTAssertTrue((was as NSDictionary).isEqual(to: ads[id] ?? [:]), "rule \(id) stays as it was")
        }
    }

    func testAgainChangesNothingAndTheResultIsTheSame() throws {
        let (first, manifest) = try folder(large), (second, _) = try folder(large)
        _ = ExtensionShims.fitRules(manifest, in: first)
        _ = ExtensionShims.fitRules(manifest, in: second)
        let once = try bytes("ads", in: first)
        XCTAssertEqual(once, try bytes("ads", in: second))
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: first), 0)
        XCTAssertEqual(once, try bytes("ads", in: first))
    }

    func testListsThatFitAreLeftByteForByte() throws {
        let lists = ["ads": [block(1, ["requestDomains": sites(140_000, "example")]),
                             block(2, ["regexFilter": "\\/[0-9]+\\.js$", "requestDomains": ["listed.example"]])],
                     // Off until the extension turns it on: not counted.
                     "more": [block(1, ["requestDomains": sites(60_000, "example")])]]
        let (folder, manifest) = try folder(lists, off: ["more"])
        let ads = try bytes("ads", in: folder), more = try bytes("more", in: folder)
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 0)
        XCTAssertEqual(try bytes("ads", in: folder), ads)
        XCTAssertEqual(try bytes("more", in: folder), more)
    }

    func testAListThatCantBeReadLeavesThePackageAsItWas() throws {
        for broken in [Data("[{".utf8), Data("{}".utf8), nil] {
            let (folder, manifest) = try folder(large)
            let images = folder.appendingPathComponent("images.json")
            if let broken { try broken.write(to: images) } else { try FileManager.default.removeItem(at: images) }
            let ads = try bytes("ads", in: folder)
            XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 0)
            XCTAssertEqual(try bytes("ads", in: folder), ads)
        }
    }

    /// One list written and the other not could still be too many, or say
    /// less than was left out.
    func testAListThatCantBeWrittenLeavesThePackageAsItWas() throws {
        let (folder, manifest) = try folder(large)
        // In the way of the second list's copy.
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("images.json.search-cut/x"), withIntermediateDirectories: true)
        let ads = try bytes("ads", in: folder), images = try bytes("images", in: folder)
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 0)
        XCTAssertEqual(try bytes("ads", in: folder), ads)
        XCTAssertEqual(try bytes("images", in: folder), images)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("ads.json.search-cut").path))
    }

    /// The second list locked, so that the first has taken its place already.
    func testAListThatCantBeReplacedPutsTheOthersBack() throws {
        let (folder, manifest) = try folder(large)
        let locked = folder.appendingPathComponent("images.json")
        let ads = try bytes("ads", in: folder), images = try bytes("images", in: folder)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked.path) }
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 0)
        XCTAssertEqual(try bytes("ads", in: folder), ads)
        XCTAssertEqual(try bytes("images", in: folder), images)
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked.path)
        // Tried again, it is cut, and nothing of Search's stays beside.
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 30_006)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["ads.json", "images.json", "manifest.json"])
    }

    /// Whatever lets something through is all still there, beside blocks
    /// cut from under it.
    func testNoAllowRuleGoes() throws {
        var lists = large
        for (n, type) in ["allow", "allowAllRequests"].enumerated() {
            lists["ads"]?.append(["id": 20 + n, "priority": 1, "action": ["type": type],
                                  "condition": ["requestDomains": sites(3_000, "deep.example"), "resourceTypes": ["main_frame"]]])
            lists["images"]?.append(["id": 30 + n, "action": ["type": type],
                                     "condition": ["regexFilter": "\\/x", "requestDomains": ["listed.example"], "resourceTypes": ["sub_frame"]]])
        }
        let (folder, manifest) = try folder(lists)
        XCTAssertGreaterThan(ExtensionShims.fitRules(manifest, in: folder), 0)
        for (name, before) in lists {
            let after = try rules(name, in: folder)
            for rule in before where (rule["action"] as? [String: Any])?["type"] as? String != "block" {
                XCTAssertTrue((rule as NSDictionary).isEqual(to: after[rule["id"] as? Int ?? 0] ?? [:]), "\(name) \(rule["id"] ?? "")")
            }
        }
    }

    /// Search quit with some lists cut and the stamp not written: prepared
    /// again at the next launch, what is there then fits.
    func testCutOffHalfWayItIsFinishedNextTime() throws {
        let (whole, manifest) = try folder(large), (half, _) = try folder(large)
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: whole), 30_006)
        try bytes("images", in: whole).write(to: half.appendingPathComponent("images.json"))
        _ = ExtensionShims.fitRules(manifest, in: half)
        let left = try ["ads", "images"].flatMap { try rules($0, in: half).values }.reduce(0) { $0 + ExtensionShims.cost($1) }
        XCTAssertLessThanOrEqual(left, ExtensionShims.ruleLimit, "WebKit takes them")
        XCTAssertNotNil(try rules("ads", in: half)[4], "the allow is there")
    }

    /// A rule for some request methods becomes one for each of them, so a
    /// small file can hold too many.
    func testRequestMethodsAreCounted() throws {
        let methods = ["get", "post", "put", "patch", "delete", "head", "options", "connect"]
        let (folder, manifest) = try folder(["ads": [block(1, ["requestDomains": sites(15_000, "a"), "requestMethods": methods]),
                                                     block(2, ["requestDomains": sites(31_000, "b")])]])
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 21_000)
    }

    /// Rules that aren't a plain list of sites are never cut: when they
    /// alone are too many, cutting the rest would only lose more.
    func testListsThatCantBeMadeToFitAreLeft() throws {
        let allow: [String: Any] = ["id": 1, "action": ["type": "allow"], "condition": ["requestDomains": sites(150_001, "example")]]
        let (folder, manifest) = try folder(["ads": [allow, block(2, ["requestDomains": sites(10, "example")])]])
        let ads = try bytes("ads", in: folder)
        XCTAssertEqual(ExtensionShims.fitRules(manifest, in: folder), 0)
        XCTAssertEqual(try bytes("ads", in: folder), ads)
    }

    func testAPatternThatEndsItsHostOnAListedSiteIsKept() {
        func beyond(_ pattern: String, _ sites: [String], _ type: String = "block") -> Bool {
            ExtensionShims.blocksBeyondItsSites(["id": 1, "action": ["type": type], "condition": ["regexFilter": pattern, "requestDomains": sites]])
        }
        XCTAssertFalse(beyond("^https:\\/\\/[a-z]+\\.example\\/x", ["example"]))
        XCTAssertFalse(beyond("\\.ads\\.example\\/x", ["other.example", "ads.example"]))
        XCTAssertFalse(beyond("^https://ads\\.example/x", ["ads.example"]))
        XCTAssertTrue(beyond("\\.[0-9a-f]+\\.js$", ["ads.example"]), "names no host")
        XCTAssertTrue(beyond("ads\\.example\\/x", ["ads.example"]), "matches on bads.example")
        XCTAssertTrue(beyond("\\.example\\/?x", ["example"]), "its slash is optional")
        XCTAssertTrue(beyond("(cdn\\.ads\\.example\\/)?x\\.js", ["ads.example"]), "its host is optional")
        XCTAssertTrue(beyond("^https:\\/\\/[a-z.]+.example\\/x", ["example"]), "its dot is any character")
        XCTAssertTrue(beyond("^https:\\/\\/[a-z]+\\.org\\/go\\.example\\/x", ["example"]), "named in the path")
        XCTAssertTrue(beyond("^https:\\/\\/a\\.example\\/x|y", ["example"]), "another choice")
        XCTAssertFalse(beyond("\\/x", ["example"], "allow"), "only blocks")
    }

    /// The number left out is Search's own, stays when the package is
    /// prepared again, and is what Settings says.
    func testPrepareKeepsHowManyWereLeftOutAndSettingsSaysIt() throws {
        let (folder, _) = try folder(large)
        let file = folder.appendingPathComponent("manifest.json")
        func manifest() throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        }
        var given = try manifest()
        given[ExtensionShims.leftOutKey] = 5
        try JSONSerialization.data(withJSONObject: given).write(to: file)
        try ExtensionShims.prepare(folder, fresh: true)
        XCTAssertEqual(try manifest()[ExtensionShims.leftOutKey] as? Int, 30_006)
        try ExtensionShims.prepare(folder, workerGeneration: 1)
        XCTAssertEqual(try manifest()[ExtensionShims.leftOutKey] as? Int, 30_006)
        let said = Extensions.cantDo(try manifest(), macOS: 26) ?? ""
        XCTAssertTrue(said.contains("Blocks less than in Chrome") && said.contains(30_006.formatted()), said)
        XCTAssertNil(Extensions.cantDo(["manifest_version": 3, "name": "Plain"], macOS: 26))
    }
}
