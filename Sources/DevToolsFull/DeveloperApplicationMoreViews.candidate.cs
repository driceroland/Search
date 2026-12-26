// Generated from Sources/DevToolsFull/DeveloperApplicationMoreViews.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

private record struct DeveloperFieldSection(string title, List<List<string>> rows) : View
{
    public string title { get; init; } = title;
    public List<List<string>> rows { get; init; } = rows;
}

internal record struct DeveloperFrameDetailsView(DeveloperToolsSession session, Uri page, string frameID, long refresh, Action<string> preview) : View
{
    public DeveloperToolsSession session { get; init; } = session;
    public Uri page { get; init; } = page;
    public string frameID { get; init; } = frameID;
    public long refresh { get; init; } = refresh;
    public Action<string> preview { get; init; } = preview;
    private DeveloperFrameNode? node;

    private List<long>? path;

    private List<DeveloperFrameDetails.Section> sections = new List<DeveloperFrameDetails.Section> {  };

    private bool hasOwner = false;

    private string? problem;
}

internal record struct DeveloperStorageBreakdownBar(DeveloperStorageBreakdown breakdown, List<(string name, double? bytes, bool approximate)> sizes) : View
{
    public DeveloperStorageBreakdown breakdown { get; init; } = breakdown;
    public List<(string name, double? bytes, bool approximate)> sizes { get; init; } = sizes;
}
