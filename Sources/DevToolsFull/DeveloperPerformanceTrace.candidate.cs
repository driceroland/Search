// Generated from Sources/DevToolsFull/DeveloperPerformanceTrace.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceAnnotation
{
    public record struct Entry(string name, ClosedRange<double> range)
    {
        public string name { get; init; } = name;
        public ClosedRange<double> range { get; init; } = range;
    }

    public record struct Link(Entry from, Entry to)
    {
        public Entry from { get; init; } = from;
        public Entry to { get; init; } = to;
    }

    public readonly Guid id;

    public readonly string label;

    public readonly ClosedRange<double> range;

    public readonly Link? link;

    public DeveloperPerformanceAnnotation(Guid id = Guid.NewGuid(), string label, ClosedRange<double> range, Link? link = null)
    {
        this.id = id;
        this.label = label;
        this.range = range;
        this.link = link;
    }

    public static DeveloperPerformanceEvent? find(Entry entry, List<DeveloperPerformanceEvent> @in)
    {
        double slack = 0.001;
        return @in.first((@event) => (((Math.Abs((@event.start - entry.range.lowerBound)) <= slack) && (Math.Abs((@event.end - entry.range.upperBound)) <= slack)) && (@event.title == entry.name)));
    }
}

internal struct DeveloperPerformanceRecordings
{
    public DeveloperPerformanceRecordings() { }

    public static readonly long limit = 5;

    public record struct Entry(string id, DateTimeOffset date, string? url, List<Timing> timings, List<DeveloperPerformanceAnnotation> annotations, List<DeveloperPerformanceScript>? scripts, double duration)
    {
        public string id { get; init; } = id;
        public DateTimeOffset date { get; init; } = date;
        public string? url { get; init; } = url;
        public List<Timing> timings { get; init; } = timings;
        public List<DeveloperPerformanceScript>? scripts { get; init; } = scripts;
        public double duration { get; init; } = duration;
    }

    public List<Entry> entries = new List<Entry> {  };

    public static string key(List<Timing> timings)
    {
        return $"{(timings.count)}-{((timings.last?.id.uuidString ?? ""))}";
    }

    public bool contains(string key)
    {
        return entries.contains((__swiftArg2_0) => (__swiftArg2_0.id == key));
    }
}

internal sealed class DeveloperPerformanceHistoryStore : ObservableObject
{
    private DeveloperPerformanceHistoryStore()
    {
    }
}

internal static class DeveloperPerformanceTrace
{
    public static readonly long processID = 1;

    public static readonly long threadID = 1;

    public static readonly string category = "devtools.timeline";

    private static readonly string annotationCategory = "search.annotation";

    public record struct Recording(List<Timing> timings, List<DeveloperPerformanceAnnotation> annotations, List<DeveloperPerformanceScript>? scripts = null)
    {
        public List<Timing> timings { get; init; } = timings;
        public List<DeveloperPerformanceAnnotation> annotations { get; init; } = annotations;
    }

    public static readonly Dictionary<string, string> chromeNames = new Dictionary<string, string> { ["RecalculateStyles"] = "UpdateLayoutTree", ["Composite"] = "CompositeLayers", ["GCEvent"] = "MajorGC" };

    public static readonly Dictionary<string, string> chromeMarkers = new Dictionary<string, string> { ["firstPaint"] = "FP", ["firstContentfulPaint"] = "FCP", ["largestContentfulPaint::Candidate"] = "LCP", ["MarkDOMContent"] = "DCL", ["MarkLoad"] = "L" };

    public static readonly Dictionary<string, string> markerNames = new Dictionary<string, string> { ["FP"] = "First Paint", ["FCP"] = "First Contentful Paint", ["LCP"] = "Largest Contentful Paint", ["DCL"] = "DOMContentLoaded event", ["L"] = "Onload event" };

    private static readonly string rundown = "ScriptRundown";

    private static readonly string rundownSource = "ScriptRundownSource";

    private static readonly HashSet<string> skipped = new[] { "TracingStartedInBrowser", "TracingStartedInPage", "TracingSessionIdForWorker", rundown, rundownSource };

    public static List<Timing> timings(Data from)
    {
        return recording(from: from).timings;
    }

    private static double? number(Any? value)
    {
        return DeveloperProtocolValue.number(value);
    }

    private static string thread(Dictionary<string, Any> @event)
    {
        var pid = (@event["pid"].map((__swiftArg7_0) => $"{(__swiftArg7_0)}") ?? "");
        var tid = (@event["tid"].map((__swiftArg8_0) => $"{(__swiftArg8_0)}") ?? "");
        return ((pid + ":") + tid);
    }

    public static string fileName(DateTimeOffset at = DateTimeOffset.UtcNow)
    {
        var formatter = new DateFormatter();
        formatter.locale = new Locale(identifier: "en_US_POSIX");
        formatter.dateFormat = "yyyyMMdd'T'HHmmss";
        return $"Trace-{(formatter.@string(from: at))}.json";
    }
}
