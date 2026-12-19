import Foundation
import XCTest
@testable import Search

/// Which of a manifest's declarativeNetRequest rules are handed to the shim
/// for the extension's own fetches (ExtensionShims.staticHeaderRules, #2022):
/// only request-header rules and the allow rules beside them, only from a
/// ruleset file inside the extension's folder.
@available(macOS 15.4, *)
final class ExtensionStaticHeaderRulesTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("static-header-rules-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func write(_ rules: [[String: Any]], to name: String, in folder: URL) throws {
        try JSONSerialization.data(withJSONObject: rules).write(to: folder.appendingPathComponent(name))
    }

    func testOnlyHeaderAndAllowRulesOfSetsWithHeaderRules() throws {
        let root = try folder()
        try write([
            [
                "id": 1,
                "action": [
                    "type": "modifyHeaders",
                    "requestHeaders": [["header": "Origin", "operation": "set", "value": "https://www.icloud.com"]],
                ],
                "condition": ["requestDomains": ["icloud.com"]],
            ],
            ["id": 2, "action": ["type": "allow"], "condition": ["urlFilter": "skip"], "priority": 2],
            ["id": 3, "action": ["type": "block"], "condition": ["urlFilter": "ads"]],
            [
                "id": 4,
                "action": ["type": "modifyHeaders", "responseHeaders": [["header": "X", "operation": "remove"]]],
                "condition": [:],
            ],
        ], to: "rules.json", in: root)
        // A blocker's list: no request-header rule, so not handed over at all.
        try write(
            [
                ["id": 1, "action": ["type": "block"], "condition": ["urlFilter": "ads"]],
                ["id": 2, "action": ["type": "allow"], "condition": ["urlFilter": "ok"]],
            ],
            to: "block.json",
            in: root
        )
        let manifest: [String: Any] = ["declarative_net_request": ["rule_resources": [
            ["id": "headers", "enabled": true, "path": "rules.json"],
            ["id": "blocking", "enabled": true, "path": "/block.json"],
        ]]]
        let sets = ExtensionShims.staticHeaderRules(manifest, in: root)
        XCTAssertEqual(Set(sets.keys), ["headers"], "a ruleset without request-header rules is left out")
        XCTAssertEqual(
            sets["headers"]?.compactMap { $0["id"] as? Int },
            [1, 2],
            "the header rule and the allow rule only"
        )
    }

    func testARulesetOutsideTheFolderIsNotRead() throws {
        let parent = try folder()
        let root = parent.appendingPathComponent("ext")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let rule: [[String: Any]] = [[
            "id": 1,
            "action": [
                "type": "modifyHeaders",
                "requestHeaders": [["header": "Referer", "operation": "set", "value": "x"]],
            ],
            "condition": [:],
        ]]
        try write(rule, to: "outside.json", in: parent)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link.json"),
            withDestinationURL: parent.appendingPathComponent("outside.json")
        )
        let manifest: [String: Any] = ["declarative_net_request": ["rule_resources": [
            ["id": "up", "path": "../outside.json"],
            ["id": "link", "path": "link.json"],
        ]]]
        XCTAssertTrue(ExtensionShims.staticHeaderRules(manifest, in: root).isEmpty)
    }

    func testNoRulesetsNoRules() {
        XCTAssertTrue(ExtensionShims.staticHeaderRules([:], in: URL(fileURLWithPath: "/nonexistent")).isEmpty)
        XCTAssertTrue(ExtensionShims.staticHeaderRules(
            ["declarative_net_request": ["rule_resources": "x"]],
            in: URL(fileURLWithPath: "/nonexistent")
        ).isEmpty)
    }
}
