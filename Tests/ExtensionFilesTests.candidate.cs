// Generated from Tests/ExtensionFilesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Tests;

private struct ExtensionFilesTests
{
    private static void testFreshInstall(Uri staged, Uri target)
    {
        makeExtension(at: staged, version: "1.0", asset: "first install");
        require((!FileManager.@default.fileExists)(atPath: target.path), "fresh-install target unexpectedly exists");
        ExtensionFiles.replace(staged, at: target);
        require((!FileManager.@default.fileExists)(atPath: staged.path), "fresh install left staging behind");
        verifyExtension(at: target, version: "1.0", asset: "first install");
    }

    private static void testReplacementAndCleanup(Uri staged, Uri target)
    {
        makeExtension(at: target, version: "1.0", asset: "old asset");
        makeExtension(at: staged, version: "2.0", asset: "new asset");
        ExtensionFiles.replace(staged, at: target);
        verifyExtension(at: target, version: "2.0", asset: "new asset");
        verifyExtension(at: staged, version: "1.0", asset: "old asset");
        FileManager.@default.removeItem(at: staged);
        verifyExtension(at: target, version: "2.0", asset: "new asset");
    }

    private static void testMissingStagingRetry(Uri staged, Uri target)
    {
        makeExtension(at: target, version: "1.0", asset: "kept asset");
        require((!FileManager.@default.fileExists)(atPath: staged.path), "staging unexpectedly exists before missing-stage test");
        expectFailure("missing staging", () => ExtensionFiles.replace(staged, at: target));
        verifyExtension(at: target, version: "1.0", asset: "kept asset");
        expectFailure("repeated missing staging", () => ExtensionFiles.replace(staged, at: target));
        verifyExtension(at: target, version: "1.0", asset: "kept asset");
        makeExtension(at: staged, version: "2.0", asset: "retried asset");
        ExtensionFiles.replace(staged, at: target);
        verifyExtension(at: target, version: "2.0", asset: "retried asset");
        verifyExtension(at: staged, version: "1.0", asset: "kept asset");
    }

    private static void testImmutableTarget(Uri staged, Uri target)
    {
        reset(staged: staged, target: target);
        makeExtension(at: target, version: "1.0", asset: "protected old asset");
        makeExtension(at: staged, version: "2.0", asset: "staged new asset");
        withImmutable(target, clearPaths: new[] { target, staged }, () => { expectFailure("immutable target", () => ExtensionFiles.replace(staged, at: target)); verifyExtension(at: target, version: "1.0", asset: "protected old asset"); verifyExtension(at: staged, version: "2.0", asset: "staged new asset"); });
        verifyExtension(at: target, version: "1.0", asset: "protected old asset");
    }

    private static void testImmutableStaging(Uri staged, Uri target)
    {
        reset(staged: staged, target: target);
        makeExtension(at: target, version: "1.0", asset: "old asset");
        makeExtension(at: staged, version: "2.0", asset: "protected staged asset");
        withImmutable(staged, clearPaths: new[] { target, staged }, () => { expectFailure("immutable staging", () => ExtensionFiles.replace(staged, at: target)); verifyExtension(at: target, version: "1.0", asset: "old asset"); verifyExtension(at: staged, version: "2.0", asset: "protected staged asset"); });
        verifyExtension(at: target, version: "1.0", asset: "old asset");
    }

    private static void makeExtension(Uri at, string version, string asset)
    {
        var files = FileManager.@default;
        files.createDirectory(at: at, withIntermediateDirectories: true);
        var assets = at.appendingPathComponent("assets", isDirectory: true);
        files.createDirectory(at: assets, withIntermediateDirectories: true);
        string manifest = $"{{\"name\":\"Swap Test\",\"version\":\"{(version)}\"}}";
        new Data(manifest.utf8).write(to: at.appendingPathComponent("manifest.json"));
        new Data(asset.utf8).write(to: assets.appendingPathComponent("icon data.txt"));
    }

    private static void reset(Uri staged, Uri target)
    {
        foreach (var path in new[] { staged, target })
        {
            FileManager.@default.removeItem(at: path);
        }
    }
}
