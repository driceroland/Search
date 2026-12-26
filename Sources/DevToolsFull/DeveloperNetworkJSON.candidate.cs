// Generated from Sources/DevToolsFull/DeveloperNetworkJSON.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperJSONOutline
{
    public static readonly string rootID = "$";

    public record struct Row(string id, long depth, string? name, List<Segment> path, Content content)
    {
        public string id { get; init; } = id;
        public long depth { get; init; } = depth;
        public string? name { get; init; } = name;
        public List<Segment> path { get; init; } = path;
        public Content content { get; init; } = content;
    }

    public static List<(long lower, long upper)>? ranges(long lower, long upper)
    {
        var count = ((upper - lower) + 1);
        if (!((count > 100)))
        {
            return null;
        }
        long size = 1;
        while (((size * 100) < count))
        {
            size *= 100;
        }
        return stride(from: lower, through: upper, by: size).map((__swiftArg1_0) => (__swiftArg1_0, Math.Min(upper, ((__swiftArg1_0 + size) - 1))));
    }
}

internal record struct DeveloperJSONTree(DeveloperJSONValue root) : View
{
    public DeveloperJSONValue root { get; init; } = root;
    private HashSet<string> expanded = new[] { DeveloperJSONOutline.rootID };

    private string? selected = null;

    private void toggle(DeveloperJSONOutline.Row row, bool recursive)
    {
        var open = expanded.contains(row.id);
        if (recursive)
        {
            var ids = DeveloperJSONOutline.expandableIDs(under: row);
            if (open)
            {
                expanded.subtract(ids);
            }
            else
            {
                expanded.formUnion(ids);
            }
        }
        else
        {
            if (open)
            {
                expanded.remove(row.id);
            }
            else
            {
                expanded.insert(row.id);
            }
        }
    }

    private static readonly long longestString = 10_000;
}
