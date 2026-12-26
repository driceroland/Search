// Generated from Sources/DevToolsFull/DeveloperApplicationMore.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperResponseHeaders
{
    public readonly List<List<string>> pairs;

    public DeveloperResponseHeaders(List<Header> headers)
    {
        pairs = headers.map((__swiftArg1_0) => new[] { __swiftArg1_0.name, __swiftArg1_0.value });
    }

    public DeveloperResponseHeaders(List<List<string>> pairs)
    {
        this.pairs = pairs.filter((__swiftArg2_0) => (__swiftArg2_0.count == 2));
    }
}

internal record struct DeveloperStorageBreakdown
{
    public record struct Part(string name, double? bytes, bool inQuota)
    {
        public string name { get; init; } = name;
        public double? bytes { get; init; } = bytes;
        public bool inQuota { get; init; } = inQuota;
    }

    public record struct Segment(string name, double bytes, double fraction)
    {
        public string name { get; init; } = name;
        public double bytes { get; init; } = bytes;
        public double fraction { get; init; } = fraction;
    }

    public static readonly string unattributed = "Other";

    public readonly List<Segment> segments;

    public readonly double total;
}

internal static class DeveloperFrameDetails
{
    public record struct Section(string title, List<List<string>> rows)
    {
        public string title { get; init; } = title;
        public List<List<string>> rows { get; init; } = rows;
    }

    public record struct Context(bool? secure = null, bool? crossOriginIsolated = null, List<string>? allowedFeatures = null, string? owner = null);

    public static List<DeveloperFrameNode.ResourceGroup> orderedGroups(DeveloperFrameNode node)
    {
        return node.groups.sorted((__swiftArg9_0, __swiftArg9_1) => (((folderOrder.firstIndex(of: __swiftArg9_0.title) ?? 99)) < ((folderOrder.firstIndex(of: __swiftArg9_1.title) ?? 99))));
    }

    public static bool opensInSources(string type)
    {
        return new[] { "Script", "StyleSheet", "Document" }.contains(type);
    }
}
