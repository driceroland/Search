// Generated from Tests/SearchTests/ExtensionOptionalGrantsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionOptionalGrantsTests
{
    private async Task<(Uri, WKWebExtension)> fixture(List<string> optional = new List<string> { "scripting", "cookies" })
    {
        var folder = FileManager.@default.temporaryDirectory.appendingPathComponent($"optional-grants-{(Guid.NewGuid())}");
        FileManager.@default.createDirectory(at: folder, withIntermediateDirectories: true);
        Dictionary<string, Any> manifest = new Dictionary<string, Any> { ["manifest_version"] = 3, ["name"] = "Optional grants", ["version"] = "1", ["permissions"] = new[] { "storage" }, ["optional_permissions"] = optional, ["host_permissions"] = new[] { "*://app.example.com/*" }, ["optional_host_permissions"] = new[] { "https://*/*", "http://*/*" } };
        JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"));
        return (folder, await new WKWebExtension(resourceBaseURL: folder));
    }

    private WKWebExtensionContext context(WKWebExtension ext)
    {
        var context = new WKWebExtensionContext(@for: ext);
        context.uniqueIdentifier = "optionalgrantsfixture";
        return context;
    }

    private WKWebExtension.MatchPattern pattern(string text)
    {
        return new WKWebExtension.MatchPattern(@string: text);
    }
}
