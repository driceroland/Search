// Generated from Tests/SearchTests/ExtensionPinnedTabTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPinnedTabTests
{
    private async Task<(Uri, WKWebExtensionContext)> context()
    {
        var folder = FileManager.@default.temporaryDirectory.appendingPathComponent($"ext-pinned-{(Guid.NewGuid())}");
        FileManager.@default.createDirectory(at: folder, withIntermediateDirectories: true);
        Dictionary<string, Any> manifest = new Dictionary<string, Any> { ["manifest_version"] = 3, ["name"] = "Pins a tab", ["version"] = "1", ["permissions"] = new[] { "tabs" } };
        JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"));
        return (folder, new WKWebExtensionContext(@for: await new WKWebExtension(resourceBaseURL: folder)));
    }
}
