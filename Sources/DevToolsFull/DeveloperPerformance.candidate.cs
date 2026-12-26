// Generated from Sources/DevToolsFull/DeveloperPerformance.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperPerformanceCategory
{
    loading,
    scripting,
    rendering,
    painting,
    system,
}

internal static class DeveloperPerformanceCategoryRawValues
{
    public static string RawValue(DeveloperPerformanceCategory value) => value switch
    {
        DeveloperPerformanceCategory.loading => "Loading",
        DeveloperPerformanceCategory.scripting => "Scripting",
        DeveloperPerformanceCategory.rendering => "Rendering",
        DeveloperPerformanceCategory.painting => "Painting",
        DeveloperPerformanceCategory.system => "System",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperPerformanceEvent(long id, string type, string title, string? detail, DeveloperPerformanceCategory category, double start, double end, long row, long? parent, List<long> children, double selfTime, Dictionary<string, string> data, List<string> stack, bool isHidden, bool hidesChildren, List<ConsoleCallFrame> frames)
{
    public long id { get; init; } = id;
    public string type { get; init; } = type;
    public string title { get; init; } = title;
    public string? detail { get; init; } = detail;
    public DeveloperPerformanceCategory category { get; init; } = category;
    public double start { get; init; } = start;
    public double end { get; init; } = end;
    public long row { get; init; } = row;
    public long? parent { get; init; } = parent;
    public Dictionary<string, string> data { get; init; } = data;
    public List<string> stack { get; init; } = stack;
    public double duration
    {
        get
        {
            return (end - start);
        }
    }

    public string activity
    {
        get
        {
            return (detail.map((__swiftArg1_0) => $"{(title)} — {(__swiftArg1_0)}") ?? title);
        }
    }
}

internal record struct DeveloperPerformanceNode(string id, string activity, DeveloperPerformanceCategory category, double selfTime, double totalTime, List<DeveloperPerformanceNode> children, bool isGroup = false, long? @event = null)
{
    public string id { get; init; } = id;
    public string activity { get; init; } = activity;
    public DeveloperPerformanceCategory category { get; init; } = category;
    public List<DeveloperPerformanceNode>? outline
    {
        get
        {
            return (children.isEmpty ? null : children);
        }
    }
}

internal record struct DeveloperPerformanceProfile
{
    public record struct NetworkBar(string url, double start, double end, string resourceType = "Other", double? responseStart = null, long? status = null, string? mimeType = null, string? encoding = null, double? transferSize = null, long redirects = 0, double redirectTime = 0.0, bool isRedirect = false, string? cacheControl = null, string? expires = null, string? pragma = null, string? networkProtocol = null, string? priority = null, string? initiatorType = null, string? initiator = null, string? source = null, double? decodedSize = null, string? contentType = null)
    {
        public string url { get; init; } = url;
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public double duration
        {
            get
            {
                return (end - start);
            }
        }

        public Dictionary<string, string> cacheHeaders
        {
            get
            {
                Dictionary<string, string> headers = new Dictionary<string, string> {  };
                if ((cacheControl is { } __swiftOptional4))
                {
                    headers["cache-control"] = __swiftOptional4;
                }
                if ((expires is { } __swiftOptional5))
                {
                    headers["expires"] = __swiftOptional5;
                }
                if ((pragma is { } __swiftOptional6))
                {
                    headers["pragma"] = __swiftOptional6;
                }
                return headers;
            }
        }
    }

    public record struct HeapPoint(double time, double bytes)
    {
        public double time { get; init; } = time;
        public double bytes { get; init; } = bytes;
    }

    public record struct PageTiming(string kind, string name, double start, double end, long row = 0, string? color = null)
    {
        public string kind { get; init; } = kind;
        public string name { get; init; } = name;
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public bool isMarker
        {
            get
            {
                return DeveloperPerformanceProfile.markerKinds.contains(kind);
            }
        }
    }

    public record struct Interaction
    {
        public readonly long @event;

        public readonly string type;

        public readonly double start;

        public readonly double end;

        public double processingStart;

        public double processingEnd;

        public long row = 0;

        public Interaction(long @event, string type, double start, double end, double? processingStart = null, double? processingEnd = null, long row = 0)
        {
            this.@event = @event;
            this.type = type;
            this.start = start;
            this.end = Math.Max(start, end);
            this.processingStart = Math.Min(Math.Max((processingStart ?? start), start), this.end);
            this.processingEnd = Math.Min(Math.Max((processingEnd ?? this.end), this.processingStart), this.end);
            this.row = row;
        }

        public double duration
        {
            get
            {
                return (end - start);
            }
        }

        public double inputDelay
        {
            get
            {
                return (processingStart - start);
            }
        }

        public double processingDuration
        {
            get
            {
                return (processingEnd - processingStart);
            }
        }

        public double presentationDelay
        {
            get
            {
                return (end - processingEnd);
            }
        }
    }

    public record struct LayoutShift(double time, double score, long? index, List<string> nodes)
    {
        public double time { get; init; } = time;
        public double score { get; init; } = score;
        public long? index { get; init; } = index;
        public List<string> nodes { get; init; } = nodes;
    }

    public record struct AnimationBar
    {
        public readonly string name;

        public readonly string kind;

        public readonly double start;

        public readonly double end;

        public readonly double activeStart;

        public readonly string state;

        public long? node;

        public long row = 0;

        public AnimationBar(string name, string kind, double start, double end, double? activeStart = null, string state = "done", long? node = null, long row = 0)
        {
            this.name = name;
            this.kind = kind;
            this.start = start;
            this.end = Math.Max(start, end);
            this.activeStart = Math.Min(Math.Max((activeStart ?? start), start), this.end);
            this.state = state;
            this.node = node;
            this.row = row;
        }

        public AnimationBar(Dictionary<string, string> data, double start, double end)
        {
            var kind = (data["kind"] ?? "Animation");
            var offset = data["activeOffset"].flatMap((__swiftArg7_0) => checked((double)(__swiftArg7_0))).flatMap((__swiftArg8_0) => (__swiftArg8_0.isFinite ? __swiftArg8_0 : null));
            this.init(name: (data["name"] ?? kind), kind: kind, start: start, end: end, activeStart: offset.map((__swiftArg9_0) => (start + __swiftArg9_0)), state: (data["state"] ?? "done"), node: data["node"].flatMap((__swiftArg10_0) => checked((long)(__swiftArg10_0))));
        }

        public double duration
        {
            get
            {
                return (end - start);
            }
        }

        public double delay
        {
            get
            {
                return (activeStart - start);
            }
        }
    }

    public record struct ShiftCluster(double start, double end, double score, Range<long> shifts)
    {
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public double score { get; init; } = score;
        public Range<long> shifts { get; init; } = shifts;
    }

    private static ShiftCluster makeCluster(List<LayoutShift> shifts, Range<long> range)
    {
        return new ShiftCluster(start: shifts[range.lowerBound].time, end: shifts[(range.upperBound - 1)].time, score: shifts[range].reduce(0, (__swiftArg11_0, __swiftArg11_1) => (__swiftArg11_0 + __swiftArg11_1.score)), shifts: range);
    }

    public ShiftCluster? cluster(long of)
    {
        return shiftClusters.first((__swiftArg12_0) => __swiftArg12_0.shifts.contains(of));
    }

    public static readonly List<string> markerKinds = new List<string> { "FP", "FCP", "DCL", "LCP", "L" };

    public static readonly double longTask = 50.0;

    public static readonly double longInteraction = 200.0;

    public static readonly HashSet<string> interactionTypes = new[] { "click", "dblclick", "auxclick", "contextmenu", "mousedown", "mouseup", "pointerdown", "pointerup", "pointercancel", "keydown", "keyup", "keypress", "touchstart", "touchend", "touchcancel" };

    public List<DeveloperPerformanceEvent> events = new List<DeveloperPerformanceEvent> {  };

    public List<NetworkBar> network = new List<NetworkBar> {  };

    public List<HeapPoint> heap = new List<HeapPoint> {  };

    public List<DeveloperPerformanceCPU.Sample> cpu = new List<DeveloperPerformanceCPU.Sample> {  };

    public List<AnimationBar> animations = new List<AnimationBar> {  };

    public long animationRows = 0;

    public double duration = 0;

    public long rows = 0;

    public List<DeveloperPerformanceScreenshot> screenshots = new List<DeveloperPerformanceScreenshot> {  };

    public List<PageTiming> pageTimings = new List<PageTiming> {  };

    public List<PageTiming> markers = new List<PageTiming> {  };

    public long timingRows = 0;

    public List<DeveloperPerformanceExtensions.Track> customTracks = new List<DeveloperPerformanceExtensions.Track> {  };

    public List<DeveloperPerformanceExtensions.Marker> extensionMarkers = new List<DeveloperPerformanceExtensions.Marker> {  };

    public List<Interaction> interactions = new List<Interaction> {  };

    public long interactionRows = 0;

    public List<long> frames = new List<long> {  };

    public List<long> longTasks = new List<long> {  };

    public List<LayoutShift> layoutShifts = new List<LayoutShift> {  };

    public List<ShiftCluster> shiftClusters = new List<ShiftCluster> {  };

    public Dictionary<string, string> pageInfo = new Dictionary<string, string> {  };

    public List<DeveloperPerformanceEvent> shown = new List<DeveloperPerformanceEvent> {  };

    public long shownRows = 0;

    public bool isEmpty
    {
        get
        {
            return ((((((((((events.isEmpty && screenshots.isEmpty) && network.isEmpty) && heap.isEmpty) && pageTimings.isEmpty) && markers.isEmpty) && layoutShifts.isEmpty) && cpu.isEmpty) && animations.isEmpty) && customTracks.isEmpty) && extensionMarkers.isEmpty);
        }
    }

    public DeveloperPerformanceScreenshot? screenshot(double at)
    {
        return (screenshots.last((__swiftArg13_0) => (__swiftArg13_0.time <= at)) ?? (screenshots.first.flatMap((__swiftArg14_0) => (((__swiftArg14_0.time - at) < 1) ? __swiftArg14_0 : null))));
    }

    public DeveloperPerformanceProfile()
    {
    }

    public void hideFunction(long id)
    {
        if (!(events.indices.contains(id)))
        {
            return;
        }
        hides.hideFunction(events[id].activity, @in: events);
        applyHides();
    }

    public void hideChildren(long id)
    {
        if (!(events.indices.contains(id)))
        {
            return;
        }
        hides.children.insert(id);
        applyHides();
    }

    public void hideRepeatingChildren(long id)
    {
        if (!(events.indices.contains(id)))
        {
            return;
        }
        hides.repeating.insert(id);
        applyHides();
    }

    public void resetChildren(long id)
    {
        hides.resetChildren(of: id, @in: events);
        applyHides();
    }

    public void resetTrace()
    {
        hides = new DeveloperFlameHides();
        applyHides();
    }

    public bool canHideChildren(long id)
    {
        return ((shown.indices.contains(id) && (!shown)[id].isHidden) && (!shown)[id].children.isEmpty);
    }

    public double overlap(DeveloperPerformanceEvent @event, ClosedRange<double> range)
    {
        return Math.Max(0, (Math.Min(@event.end, range.upperBound) - max)(@event.start, range.lowerBound));
    }

    public List<DeveloperPerformanceEvent> log(ClosedRange<double> @in, string filter = "", double minimum = 0, long limit = 5_000)
    {
        List<DeveloperPerformanceEvent> found = new List<DeveloperPerformanceEvent> {  };
        foreach (var @event in events)
        {
            if (!((@event.duration >= minimum)))
            {
                continue;
            }
            if ((!filter.isEmpty) && (!@event.activity.localizedCaseInsensitiveContains)(filter))
            {
                continue;
            }
            found.append(@event);
            if ((found.count >= limit))
            {
                break;
            }
        }
        return found;
    }
}

internal record struct DeveloperFlameWindow
{
    public double lower;

    public double upper;

    public static readonly double least = 0.02;

    public DeveloperFlameWindow(double lower, double upper)
    {
        this.lower = lower;
        this.upper = upper;
    }

    public DeveloperFlameWindow(ClosedRange<double> range)
    {
        this.init(lower: range.lowerBound, upper: range.upperBound);
    }

    public double x(double time, double width)
    {
        return ((((time - lower)) / span) * width);
    }

    public double time(double atX, double width)
    {
        return ((lower + (atX / max))(width, 1) * span);
    }

    public Self zoomed(double by, double around, ClosedRange<double> @in)
    {
        if (!((by > 0)))
        {
            return this;
        }
        var whole = (@in.upperBound - @in.lowerBound);
        var next = Math.Min(whole, Math.Max(Self.least, (span / by)));
        var ratio = Math.Min(1, Math.Max(0, (((around - lower)) / span)));
        return new Self(lower: (around - (ratio * next)), upper: ((around - (ratio * next)) + next)).clamped(to: @in);
    }

    public Self panned(double by, ClosedRange<double> @in)
    {
        return new Self(lower: (lower + by), upper: (upper + by)).clamped(to: @in);
    }

    public Self clamped(ClosedRange<double> to)
    {
        var width = Math.Min((upper - lower), (to.upperBound - to.lowerBound));
        var start = lower;
        if ((start < to.lowerBound))
        {
            start = to.lowerBound;
        }
        if (((start + width) > to.upperBound))
        {
            start = (to.upperBound - width);
        }
        return new Self(lower: start, upper: (start + width));
    }
}

internal static class DeveloperOverviewDrag
{
    public enum Grab
    {
        lower,
        upper,
        slide,
        choose,
    }
}

internal static class DeveloperPerformanceRuler
{
    public static double step(double span, double width, double spacing = 80)
    {
        if (!((span > 0) && (width > 0)))
        {
            return 1;
        }
        var least = ((span * spacing) / width);
        var power = Math.Pow(10, Math.Floor(log10(least)));
        foreach (var multiple in new[] { 1.0, 2, 5, 10 })
        {
            return (power * multiple);
        }
        return (power * 10);
    }

    public static string label(double milliseconds)
    {
        var value = Math.Abs(milliseconds);
        if ((value == 0))
        {
            return "0 ms";
        }
        if ((value < 1))
        {
            return $"{(trimmed((milliseconds * 1_000), digits: 0))} µs";
        }
        if ((value < 1_000))
        {
            return $"{(trimmed(milliseconds, digits: ((value < 10) ? 1 : 0)))} ms";
        }
        return $"{(trimmed((milliseconds / 1_000), digits: 2))} s";
    }

    private static string trimmed(double value, long digits)
    {
        var text = new String(format: $"%.{(digits)}f", value);
        if (text.contains("."))
        {
            while (text.hasSuffix("0"))
            {
                text.removeLast();
            }
            if (text.hasSuffix("."))
            {
                text.removeLast();
            }
        }
        return text;
    }
}

internal static class DeveloperPerformanceAnimationTrack
{
    public static readonly string type = "AnimationBar";

    public static readonly long limit = 2_000;
}
