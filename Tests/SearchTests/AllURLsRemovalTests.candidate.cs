// Generated from Tests/SearchTests/AllURLsRemovalTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AllURLsRemovalTests
{
    private async Task<(Uri, WKWebExtension)> fixture()
    {
        var folder = FileManager.@default.temporaryDirectory.appendingPathComponent($"all-urls-{(Guid.NewGuid())}");
        FileManager.@default.createDirectory(at: folder, withIntermediateDirectories: true);
        Dictionary<string, Any> manifest = new Dictionary<string, Any> { ["manifest_version"] = 3, ["name"] = "All URLs", ["version"] = "1", ["host_permissions"] = new[] { "https://www.figma.com/*" }, ["optional_host_permissions"] = new[] { "<all_urls>" } };
        JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"));
        return (folder, await new WKWebExtension(resourceBaseURL: folder));
    }
}
