// Generated from Sources/DevToolsFull/DeveloperPerformanceGrouping.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperPerformanceGrouping
{
    none,
    activity,
    category,
    domain,
    subdomain,
    url,
    frame,
}

internal static class DeveloperPerformanceGroupingRawValues
{
    public static string RawValue(DeveloperPerformanceGrouping value) => value switch
    {
        DeveloperPerformanceGrouping.none => "No grouping",
        DeveloperPerformanceGrouping.activity => "Group by activity",
        DeveloperPerformanceGrouping.category => "Group by category",
        DeveloperPerformanceGrouping.domain => "Group by domain",
        DeveloperPerformanceGrouping.subdomain => "Group by subdomain",
        DeveloperPerformanceGrouping.url => "Group by URL",
        DeveloperPerformanceGrouping.frame => "Group by frame",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperPerformanceTextFilter(string text = "", bool matchCase = false, bool regex = false)
{
    public bool isEmpty
    {
        get
        {
            return text.isEmpty;
        }
    }

    public bool isValid
    {
        get
        {
            return (((!regex) || text.isEmpty) || (expression != null));
        }
    }

    private static List<DeveloperPerformanceNode> prune(List<DeveloperPerformanceNode> nodes, Func<string, bool> match)
    {
        return nodes.compactMap((node) => { var children = prune(node.children, match); if (!((match(node.activity) || (!children.isEmpty)))) {     return null; } var kept = node; kept.children = children; return kept; });
    }
}

internal record struct DeveloperPerformanceStackFrame(long id, string activity, DeveloperPerformanceCategory category, double totalTime, bool isSelected)
{
    public long id { get; init; } = id;
    public string activity { get; init; } = activity;
    public DeveloperPerformanceCategory category { get; init; } = category;
    public double totalTime { get; init; } = totalTime;
    public bool isSelected { get; init; } = isSelected;
}
