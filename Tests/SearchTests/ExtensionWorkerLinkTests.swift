import Foundation
import XCTest
@testable import Search

@available(macOS 15.4, *)
final class ExtensionWorkerLinkTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("worker-link-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func package(worker: String, version: Int = 3, background: [String: Any] = [:]) throws -> URL {
        let folder = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var settings = background
        settings["service_worker"] = worker
        let manifest: [String: Any] = [
            "manifest_version": version,
            "name": "Made Up",
            "version": "1.0",
            "background": settings,
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        return folder
    }

    func testCryptoKeyBackgroundSelectionRespectsExistingExecutionRequirements() throws {
        let worker = "worker.js"
        let both = "indexedDB.open('fixture'); crypto.subtle.generateKey({});"
        let cases: [(String, Int, [String: Any], String, [String]?)] = [
            ("classic", 3, [:], both, [ExtensionShims.file, worker]),
            ("module", 3, ["type": "module"], both, [ExtensionShims.file, ExtensionShims.backgroundEntry]),
            (
                "previously prepared module",
                3,
                ["type": "module", "scripts": [ExtensionShims.file, worker]],
                both,
                [ExtensionShims.file, ExtensionShims.backgroundEntry]
            ),
            ("database only", 3, [:], "indexedDB.open('fixture');", nil),
            ("key only", 3, [:], "crypto.subtle.generateKey({});", nil),
            ("worker features", 3, [:], both + "self.skipWaiting();", nil),
            ("explicit worker", 3, ["preferred_environment": "service_worker"], both, nil),
            ("explicit page", 3, ["page": "existing.html"], both, nil),
            ("explicit scripts", 3, ["scripts": ["existing.js"]], both, [ExtensionShims.file, "existing.js"]),
            ("MV2", 2, [:], both, nil),
        ]
        for (name, version, background, source, expected) in cases {
            let folder = try package(worker: worker, version: version, background: background)
            let manifestURL = folder.appendingPathComponent("manifest.json")
            try source.write(to: folder.appendingPathComponent(worker), atomically: true, encoding: .utf8)
            try ExtensionShims.prepare(folder, fresh: true)
            try ExtensionShims.prepare(folder, workerGeneration: 1)
            let manifest = try XCTUnwrap(
                JSONSerialization
                    .jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
            )
            let settings = try XCTUnwrap(manifest["background"] as? [String: Any])
            XCTAssertEqual(settings["scripts"] as? [String], expected, name)
            XCTAssertEqual(settings["service_worker"] as? String, worker, name)
        }
    }

    func testWorkerLinkInsidePackageBecomesShimmedCopy() throws {
        let folder = try package(worker: "background-143.js")
        try "console.log('made up worker');\n".write(
            to: folder.appendingPathComponent("background.js"),
            atomically: true,
            encoding: .utf8
        )
        try FileManager.default.createSymbolicLink(
            atPath: folder.appendingPathComponent("background-143.js").path,
            withDestinationPath: "background.js"
        )

        try ExtensionShims.prepare(folder, fresh: true)

        let worker = folder.appendingPathComponent("background-143.js")
        XCTAssertEqual(try worker.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink, false)
        let source = try String(contentsOf: worker, encoding: .utf8)
        XCTAssertTrue(source.hasPrefix(ExtensionShims.marker))
        XCTAssertTrue(source.hasSuffix("console.log('made up worker');\n"))
        XCTAssertEqual(
            try String(contentsOf: folder.appendingPathComponent("background.js"), encoding: .utf8),
            "console.log('made up worker');\n"
        )
    }

    func testWorkerUnderLinkedFolderOutsidePackageIsLeftAlone() throws {
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let bystander = outside.appendingPathComponent("bg.js")
        try "made up bystander\n".write(to: bystander, atomically: true, encoding: .utf8)
        let decoy = outside.appendingPathComponent("decoy.js")
        try "made up decoy\n".write(to: decoy, atomically: true, encoding: .utf8)

        let folder = try package(worker: "sub/bg.js")
        try "made up target\n".write(to: folder.appendingPathComponent("real.js"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: bystander)
        try FileManager.default.createSymbolicLink(
            atPath: bystander.path,
            withDestinationPath: folder.appendingPathComponent("real.js").path
        )
        try FileManager.default.createSymbolicLink(
            atPath: folder.appendingPathComponent("sub").path,
            withDestinationPath: outside.path
        )

        try ExtensionShims.prepare(folder, fresh: true)

        XCTAssertEqual(try bystander.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink, true)
        XCTAssertEqual(
            try FileManager.default.destinationOfSymbolicLink(atPath: bystander.path),
            folder.appendingPathComponent("real.js").path
        )
        XCTAssertEqual(
            try String(contentsOf: folder.appendingPathComponent("real.js"), encoding: .utf8),
            "made up target\n"
        )
        XCTAssertEqual(try String(contentsOf: decoy, encoding: .utf8), "made up decoy\n")
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: outside.path).sorted(),
            ["bg.js", "decoy.js"]
        )
    }
}
