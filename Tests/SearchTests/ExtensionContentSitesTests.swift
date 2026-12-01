import AppKit
import WebKit
import XCTest
@testable import Search

@available(macOS 15.4, *)
@MainActor
final class ExtensionContentSitesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func fixture(extra: [String: Any] = [:]) async throws -> (URL, WKWebExtensionContext) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let matches = (0..<256).map { "https://site\($0).invalid/watch/*" }
            + ["https://*.example.com/watch/*", "http://localhost/allowed*", "file:///*"]
        var manifest: [String: Any] = [
            "manifest_version": 3, "name": "Content sites", "version": "1",
            "host_permissions": ["https://backend.invalid/*"],
            "content_scripts": [["matches": matches, "js": ["content.js"], "run_at": "document_start"]],
        ]
        manifest.merge(extra) { _, newer in newer }
        try Data("void 0".utf8).write(to: folder.appendingPathComponent("worker.js"))
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("page.html"))
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("void 0".utf8).write(to: folder.appendingPathComponent("content.js"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        let context = WKWebExtensionContext(for: ext)
        Extensions.grantSites(context)
        Extensions.fence(context)
        return (folder, context)
    }

    func testUnvisitedContentSitesKeepLogicalPermissionsWithoutNativeBuffers() async throws {
        let (folder, context) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(Set(context.grantedPermissionMatchPatterns.keys.map(\.string)), ["https://backend.invalid/*"])
        XCTAssertTrue(context.hasAccess(to: try XCTUnwrap(URL(string: "https://backend.invalid/api"))))
        XCTAssertTrue(ExtensionContentSites.contains("https://site123.invalid/*", in: context))
        XCTAssertFalse(ExtensionContentSites.contains("https://unasked.invalid/*", in: context))
        XCTAssertFalse(ExtensionContentSites.contains("file:///*", in: context))
        let all = ExtensionContentSites.logical(in: context).map(\.string)
        XCTAssertTrue(all.contains("https://site123.invalid/watch/*"))
    }

    func testMaterializedPatternsKeepSchemePathAndExactHost() async throws {
        let (folder, context) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let patterns = ExtensionContentSites.patterns(in: context, hosts: ["news.example.com", "unasked.invalid"])
        XCTAssertEqual(Set(patterns.map(\.string)), ["https://news.example.com/watch/*"])
        let pattern = try XCTUnwrap(patterns.first)
        XCTAssertTrue(pattern.matches(try XCTUnwrap(URL(string: "https://news.example.com/watch/1"))))
        for text in ["http://news.example.com/watch/1", "https://news.example.com/outside",
                     "https://other.example.com/watch/1", "https://news.example.com.evil.invalid/watch/1"] {
            XCTAssertFalse(pattern.matches(try XCTUnwrap(URL(string: text))), text)
        }
    }

    func testBackgroundAndOptionalAPIsKeepUnvisitedSites() async throws {
        let variants: [[String: Any]] = [
            ["background": ["service_worker": "worker.js"]],
            ["permissions": ["cookies"]],
            ["optional_permissions": ["webRequest"]],
            ["optional_permissions": ["declarativeNetRequestWithHostAccess"]],
            ["action": ["default_popup": "page.html"]],
        ]
        for extra in variants {
            let (folder, context) = try await fixture(extra: extra)
            defer { try? FileManager.default.removeItem(at: folder) }
            XCTAssertTrue(ExtensionContentSites.requiresEagerSites(context.webExtension))
            XCTAssertTrue(ExtensionContentSites.declared(in: context).isEmpty)
            XCTAssertTrue(context.hasAccess(to: try XCTUnwrap(URL(string: "https://site123.invalid/watch/1"))))
        }
    }

    func testRestrictedAndDeniedSitesAreNotReportedAsGranted() async throws {
        let (folder, context) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = context.uniqueIdentifier
        defer { Store.settings.removeObject(forKey: "extensions.sites.\(id)") }
        let denied = try WKWebExtension.MatchPattern(string: "https://secret.example.com/*")
        context.setPermissionStatus(.deniedExplicitly, for: denied)
        XCTAssertFalse(ExtensionContentSites.contains(denied.string, in: context))
        for mode in [SiteAccess.Mode.some, .click] {
            SiteAccess(mode: mode, hosts: ["news.example.com"]).save(id)
            XCTAssertTrue(ExtensionContentSites.logical(in: context).isEmpty)
        }
    }
}
