// Generated from Sources/Search/ICloudStandIn.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ICloudFolderEngine : ICloudEngine
{
    private record struct Stored(Data data, DateTimeOffset at);

    public readonly Uri folder;

    public string? only;

    private List<string> due = new List<string> {  };

    private Dictionary<string, Data> seen = new Dictionary<string, Data> {  };

    public ICloudFolderEngine(Uri folder)
    {
        this.folder = folder;
    }

    private Uri @file(string key)
    {
        return folder.appendingPathComponent((key + ".json"));
    }

    public void save(List<string> keys)
    {
        foreach (var key in keys)
        {
            due.append(key);
        }
    }

    public async Task send()
    {
        flush();
    }

    public async Task eraseZone()
    {
    }

    public void close()
    {
    }
}
