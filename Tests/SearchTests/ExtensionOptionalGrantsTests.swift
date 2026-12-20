import WebKit
import XCTest
@testable import Search

/// What an extension was given through permissions.request comes back at
/// the next load, as in Chrome (idea 1601: Trellus lost "scripting" and
/// every website at each relaunch).
@available(macOS 15.4, *)
@MainActor
final class ExtensionOptionalGrantsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func fixture(optional: [String] = ["scripting", "cookies"]) async throws -> (URL, WKWebExtension) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("optional-grants-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3,
            "name": "Optional grants",
            "version": "1",
            "permissions": ["storage"],
            "optional_permissions": optional,
            "host_permissions": ["*://app.example.com/*"],
            "optional_host_permissions": ["https://*/*", "http://*/*"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        return (folder, try await WKWebExtension(resourceBaseURL: folder))
    }

    private func defaults() -> UserDefaults {
        let name = "optional-grants-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func context(_ ext: WKWebExtension) -> WKWebExtensionContext {
        let context = WKWebExtensionContext(for: ext)
        context.uniqueIdentifier = "optionalgrantsfixture"
        return context
    }

    private func pattern(_ text: String) throws -> WKWebExtension
        .MatchPattern {
        try WKWebExtension.MatchPattern(string: text)
    }

    func testOnlyOptionalGrantsAreKeptAndComeBack() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = defaults()
        let running = context(ext)
        ExtensionOptionalGrants.changed(
            running,
            permissions: ["scripting", "storage", "tabs"],
            patterns: [
                try pattern("https://*/*"),
                try pattern("*://app.example.com/*"),
                try pattern("file:///*"),
            ],
            granted: true,
            in: store
        )
        let kept = ExtensionOptionalGrants.kept(running.uniqueIdentifier, in: store)
        XCTAssertEqual(kept.permissions, ["scripting"], "required and unnamed permissions aren't kept")
        XCTAssertEqual(kept.origins, ["https://*/*"], "required sites and files aren't kept")

        let next = context(ext)
        ExtensionOptionalGrants.restore(next, access: SiteAccess(mode: .all, hosts: []), in: store)
        XCTAssertEqual(next.permissionStatus(for: .scripting), .grantedExplicitly)
        XCTAssertNotEqual(next.permissionStatus(for: .cookies), .grantedExplicitly)
        XCTAssertTrue(next.grantedPermissionMatchPatterns.keys.contains { $0.string == "https://*/*" })
    }

    func testANarrowerRunsOnKeepsSitesOut() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = defaults()
        ExtensionOptionalGrants.changed(
            context(ext),
            permissions: ["scripting"],
            patterns: [try pattern("https://*/*")],
            granted: true,
            in: store
        )
        let next = context(ext)
        ExtensionOptionalGrants.restore(next, access: SiteAccess(mode: .some, hosts: ["example.org"]), in: store)
        XCTAssertEqual(next.permissionStatus(for: .scripting), .grantedExplicitly)
        XCTAssertFalse(next.grantedPermissionMatchPatterns.keys.contains { $0.string == "https://*/*" })
    }

    func testGivenBackIsStruckOff() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = defaults()
        let running = context(ext)
        ExtensionOptionalGrants.changed(
            running,
            permissions: ["scripting", "cookies"],
            patterns: [try pattern("https://*/*"), try pattern("http://*/*")],
            granted: true,
            in: store
        )
        ExtensionOptionalGrants.changed(
            running,
            permissions: ["cookies"],
            patterns: [try pattern("http://*/*")],
            granted: false,
            in: store
        )
        let kept = ExtensionOptionalGrants.kept(running.uniqueIdentifier, in: store)
        XCTAssertEqual(kept.permissions, ["scripting"])
        XCTAssertEqual(kept.origins, ["https://*/*"])
        ExtensionOptionalGrants.changed(
            running,
            permissions: ["scripting"],
            patterns: [try pattern("https://*/*")],
            granted: false,
            in: store
        )
        XCTAssertNil(store.dictionary(forKey: ExtensionOptionalGrants.key(running.uniqueIdentifier)))
    }

    func testAPermissionTheManifestNoLongerNamesIsNotGranted() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = defaults()
        ExtensionOptionalGrants.changed(
            context(ext),
            permissions: ["scripting"],
            patterns: [],
            granted: true,
            in: store
        )
        let (newer, updated) = try await fixture(optional: ["cookies"])
        defer { try? FileManager.default.removeItem(at: newer) }
        let next = context(updated)
        ExtensionOptionalGrants.restore(next, access: SiteAccess(mode: .all, hosts: []), in: store)
        XCTAssertNotEqual(next.permissionStatus(for: .scripting), .grantedExplicitly)
        XCTAssertNil(
            store.dictionary(forKey: ExtensionOptionalGrants.key(next.uniqueIdentifier)),
            "struck off, so a later version naming it again asks again"
        )
    }

    func testNarrowingRunsOnForgetsSitesEvenWhenNotLoaded() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = defaults()
        let running = context(ext)
        ExtensionOptionalGrants.changed(
            running,
            permissions: ["scripting"],
            patterns: [try pattern("https://*/*")],
            granted: true,
            in: store
        )
        ExtensionOptionalGrants.forgetSites(running.uniqueIdentifier, in: store)
        let kept = ExtensionOptionalGrants.kept(running.uniqueIdentifier, in: store)
        XCTAssertEqual(kept.permissions, ["scripting"])
        XCTAssertEqual(kept.origins, [])
        let next = context(ext)
        ExtensionOptionalGrants.restore(next, access: SiteAccess(mode: .all, hosts: []), in: store)
        XCTAssertFalse(next.grantedPermissionMatchPatterns.keys.contains { $0.string == "https://*/*" })
    }
}
