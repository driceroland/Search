// Generated from Sources/DevToolsFull/DeveloperPerformanceSidebar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceSidebar(List<Insight> insights, List<DeveloperPerformanceAnnotation> annotations, Action<Insight> chooseInsight, Action<Insight, Insight.Row> chooseRow, Action<DeveloperPerformanceAnnotation> showAnnotation, Action<Guid> deleteAnnotation) : View
{
    public List<Insight> insights { get; init; } = insights;
    public List<DeveloperPerformanceAnnotation> annotations { get; init; } = annotations;
    public Action<Insight> chooseInsight { get; init; } = chooseInsight;
    public Action<Insight, Insight.Row> chooseRow { get; init; } = chooseRow;
    public Action<DeveloperPerformanceAnnotation> showAnnotation { get; init; } = showAnnotation;
    public Action<Guid> deleteAnnotation { get; init; } = deleteAnnotation;
    public string? open;

    public string? hovered;

    public enum Tab
    {
        insights,
        annotations,
    }

    public static class TabRawValues
    {
        public static string RawValue(Tab value) => value switch
        {
            Tab.insights => "Insights",
            Tab.annotations => "Annotations",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }
}
