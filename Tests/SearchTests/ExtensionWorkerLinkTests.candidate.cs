// Generated from Tests/SearchTests/ExtensionWorkerLinkTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionWorkerLinkTests
{
    private Uri root;

    private Uri package(string worker, long version = 3, Dictionary<string, Any> background = new Dictionary<string, Any> {  })
    {
        var folder = root.appendingPathComponent(Guid.NewGuid().uuidString);
        FileManager.@default.createDirectory(at: folder, withIntermediateDirectories: true);
        var settings = background;
        settings["service_worker"] = worker;
        Dictionary<string, Any> manifest = new Dictionary<string, Any> { ["manifest_version"] = version, ["name"] = "Made Up", ["version"] = "1.0", ["background"] = settings };
        JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"));
        return folder;
    }
}
