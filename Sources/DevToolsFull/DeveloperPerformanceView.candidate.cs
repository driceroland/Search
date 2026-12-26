// Generated from Sources/DevToolsFull/DeveloperPerformanceView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperPerformanceView : View
{
    public DeveloperToolsSession session;

    private long? selected;

    private long? selectedShift;

    private DeveloperPerformanceExtensions.Selection? selectedCustom;

    private long? hovered;

    private CGPoint? pointer;

    private double offset = 0;

    private OverviewDrag? overviewDrag;

    private FlameDrag? flameDrag;

    private string? cleared;

    private bool stopAfterLoad = false;

    private bool sawLoading = false;

    private bool captureSettingsShown = false;

    private bool jsSamplesDisabled = false;

    private bool addingAnnotation = false;

    private string annotationLabel = "";

    private ClosedRange<double>? annotationRange;

    private bool memory = false;

    private CGPoint? overviewHover;

    private List<DeveloperPerformanceInsight> insights = new List<DeveloperPerformanceInsight> {  };

    private string? openInsight;

    private string? hoveredInsight;

    private bool showSidebar = true;

    private bool dimThirdParties = false;

    private bool flameFocused;

    private bool findShown = false;

    private string findQuery = "";

    private List<long> findMatches = new List<long> {  };

    private long? findIndex;

    private long findFocus = 0;

    private long? linkingFrom;

    private List<(long from, long to)> links = new List<(long from, long to)> {  };

    private DeveloperPerformanceHistoryStore history;

    public DeveloperPerformanceView(DeveloperToolsSession session)
    {
        _session = new ObservedObject(wrappedValue: session);
        _history = new ObservedObject(wrappedValue: DeveloperPerformanceHistoryStore.of(session));
    }

    private static readonly double rulerHeight = 18;

    private static readonly double trackHeight = 18;

    private static readonly double auxiliaryTrackHeight = 48;

    private double annotationHeight
    {
        get
        {
            return (rangeAnnotations.isEmpty ? 0 : 22);
        }
    }

    private List<DeveloperPerformanceAnnotation> rangeAnnotations
    {
        get
        {
            return session.timelineAnnotations.filter((__swiftArg1_0) => (__swiftArg1_0.link == null));
        }
    }

    private double lanesTop
    {
        get
        {
            return (((Self.rulerHeight + annotationHeight) + Self.trackHeight) + tracks.reduce)(0, (__swiftArg2_0, __swiftArg2_1) => (__swiftArg2_0 + __swiftArg2_1.height));
        }
    }

    private static readonly double rowHeight = 17;

    private static readonly double barHeight = 14;

    private (Track track, double top)? track(double at)
    {
        var top = (Self.rulerHeight + annotationHeight);
        foreach (var entry in tracks)
        {
            if (((at >= top) && (at < (top + entry.height))))
            {
                return (entry.track, top);
            }
            top += entry.height;
        }
        return null;
    }

    public static Color extensionColor(string name)
    {
        var rgb = DeveloperPerformanceExtensions.rgb(name);
        return new Color(red: rgb.red, green: rgb.green, blue: rgb.blue);
    }

    private record struct OverviewDrag(DeveloperOverviewDrag.Grab grab, DeveloperFlameWindow original, double from)
    {
        public DeveloperOverviewDrag.Grab grab { get; init; } = grab;
        public DeveloperFlameWindow original { get; init; } = original;
        public double from { get; init; } = from;
    }

    private record struct FlameDrag(DeveloperFlameWindow window, double offset)
    {
        public DeveloperFlameWindow window { get; init; } = window;
        public double offset { get; init; } = offset;
    }

    private string timelineKey
    {
        get
        {
            return $"{(session.timeline.count)}-{((session.timeline.last?.id.uuidString ?? ""))}";
        }
    }

    private CGRect entryRect(DeveloperPerformanceEvent @event, double width, double top)
    {
        var left = checked((double)(window.x(@event.start, width: width)));
        var right = checked((double)(window.x(@event.end, width: width)));
        return new CGRect(x: left, y: (((top + CGFloat)(@event.row) * Self.rowHeight) - offset), width: Math.Max(1, (right - left)), height: (Self.rowHeight - 1));
    }

    private void afterHide()
    {
        if ((selected is { } __swiftOptional7) && profile.shown.indices.contains(__swiftOptional7) && profile.shown[__swiftOptional7].isHidden)
        {
            this.selected = null;
        }
        hovered = null;
        offset = clampedOffset(offset);
        if (findShown)
        {
            refind(jump: false);
        }
    }

    private (double left, double right) trackSpan(double start, double end, double width)
    {
        return (checked((double)(Math.Max((-1), window.x(start, width: width)))), checked((double)(Math.Min((width + 1), window.x(end, width: width)))));
    }

    private static readonly List<(string name, Color color)> cpuLayers = new List<(string name, Color color)> { ("Main thread", DeveloperPerformanceCategory.loading.color), ("Worker threads", DeveloperPerformanceCategory.painting.color), ("WebKit threads", DeveloperPerformanceCategory.rendering.color), ("Other threads", DeveloperPerformanceCategory.system.color) };

    private static List<double> cpuTops(DeveloperPerformanceCPU.Sample sample)
    {
        var main = (sample.main ?? 0);
        var workers = (main + ((sample.workers ?? 0)));
        var webkit = (workers + ((sample.webkit ?? 0)));
        return new[] { main, workers, webkit, Math.Max(webkit, sample.usage) };
    }

    private DeveloperPerformanceEvent? hit(CGPoint location)
    {
        if (!((location.y > lanesTop)))
        {
            return null;
        }
        var row = checked((long)(((((location.y - lanesTop) + offset)) / Self.rowHeight)));
        var width = checked((double)(Math.Max(flameSize.width, 1)));
        var time = window.time(atX: checked((double)(location.x)), width: width);
        return profile.@event(at: time, row: row, tolerance: ((2 / width) * window.span));
    }

    private double clampedOffset(double value)
    {
        var content = ((checked((double)(profile.shownRows)) * Self.rowHeight) + lanesTop);
        return Math.Min(Math.Max(0, ((content - flameSize.height) + Self.rowHeight)), Math.Max(0, value));
    }

    private double anchor
    {
        get
        {
            if (!((pointer is { } __swiftOptional13)))
            {
                return (((window.lower + window.upper)) / 2);
            }
            return window.time(atX: checked((double)(__swiftOptional13.x)), width: checked((double)(Math.Max(flameSize.width, 1))));
        }
    }

    private void show(ClosedRange<double> range)
    {
        var span = (range.upperBound - range.lowerBound);
        var pad = Math.Max((span * 0.15), 2, DeveloperFlameWindow.least);
        var bounds = profile.bounds;
        var lower = Math.Max(bounds.lowerBound, (range.lowerBound - pad));
        var upper = Math.Min(bounds.upperBound, Math.Max((lower + DeveloperFlameWindow.least), (range.upperBound + pad)));
        window = new DeveloperFlameWindow(lower: lower, upper: upper).clamped(to: bounds);
    }

    private void @record()
    {
        stopAfterLoad = false;
        session.toggleTimeline();
    }

    private void beginAnnotation(ClosedRange<double> range)
    {
        annotationRange = range;
        annotationLabel = "";
        addingAnnotation = true;
    }

    private void reloadAndRecord()
    {
        if (!((!session.recordingTimeline)))
        {
            return;
        }
        stopAfterLoad = true;
        sawLoading = false;
        session.toggleTimeline(reloading: true);
    }

    private void openFind()
    {
        if (!((!profile.isEmpty) && (!session.recordingTimeline)))
        {
            return;
        }
        findShown = true;
        findFocus += 1;
        refind(jump: false);
    }

    private void annotationsChanged(List<DeveloperPerformanceAnnotation> annotations)
    {
        relink(annotations);
        history.history.update(timelineKey, annotations: annotations);
    }

    private void showRecording(DeveloperPerformanceRecordings.Entry entry)
    {
        if (!((!session.recordingTimeline) && (entry.id != timelineKey)))
        {
            return;
        }
        history.history.update(timelineKey, annotations: session.timelineAnnotations);
        cleared = null;
        session.loadTimeline(entry.timings, annotations: entry.annotations, scripts: entry.scripts);
    }

    private void saveProfile()
    {
        if (!((!session.recordingTimeline) && (!profile.isEmpty)))
        {
            return;
        }
        DeveloperPerformanceFiles.save(session);
    }

    private void loadProfile()
    {
        if (!((!session.recordingTimeline)))
        {
            return;
        }
        DeveloperPerformanceFiles.load(into: session);
    }

    private void lendKeys()
    {
        DeveloperPanelKeys.performance = new DeveloperPanelKeys.Performance(save: () => saveProfile(), load: () => loadProfile(), find: () => openFind());
    }

    private void rebuild()
    {
        if (!((timelineKey != cleared)))
        {
            return;
        }
        var fresh = new DeveloperPerformanceProfile(session.timeline);
        profile = fresh;
        insights = DeveloperPerformanceInsights.all(fresh, page: session.address);
        thirdParty = DeveloperPerformanceThirdParties.dimmed(fresh, page: session.address);
        openInsight = null;
        hoveredInsight = null;
        window = new DeveloperFlameWindow(fresh.bounds);
        breadcrumbs.reset(fresh.bounds);
        selected = null;
        selectedShift = null;
        selectedCustom = null;
        hovered = null;
        offset = 0;
        linkingFrom = null;
        relink(session.timelineAnnotations);
        findIndex = null;
        refind(jump: false);
        if ((!session.timeline.isEmpty))
        {
            history.history.add(session.timeline, annotations: session.timelineAnnotations, url: session.address?.absoluteString, scripts: session.timelineScripts);
        }
    }
}

internal static class DeveloperPerformanceFiles
{
    private static readonly string includeScriptsKey = "developerTools.performance.includeScripts";

    private static void report(Error error)
    {
        var alert = new NSAlert();
        alert.messageText = "Couldn't open or save the profile";
        alert.informativeText = error.localizedDescription;
        alert.runModal();
    }
}

private record struct DeveloperPerformanceOverviewChart(DeveloperPerformanceProfile profile) : View
{
    public DeveloperPerformanceProfile profile { get; init; } = profile;
}

private record struct DeveloperPerformanceDetails(DeveloperToolsSession session, DeveloperPerformanceProfile profile, ClosedRange<double> range, DeveloperPerformanceEvent? selected, long? shift, DeveloperPerformanceExtensions.Summary? custom, Action<long> choose, Action<long, long> reveal) : View
{
    public DeveloperToolsSession session { get; init; } = session;
    public DeveloperPerformanceProfile profile { get; init; } = profile;
    public ClosedRange<double> range { get; init; } = range;
    public DeveloperPerformanceEvent? selected { get; init; } = selected;
    public long? shift { get; init; } = shift;
    public DeveloperPerformanceExtensions.Summary? custom { get; init; } = custom;
    public Action<long> choose { get; init; } = choose;
    public Action<long, long> reveal { get; init; } = reveal;
    private string filter = "";

    private double minimum = 0.0;

    private List<DeveloperPerformanceNode> nodes = new List<DeveloperPerformanceNode> {  };

    private List<DeveloperPerformanceNode> unfiltered = new List<DeveloperPerformanceNode> {  };

    private List<DeveloperPerformanceEvent> log = new List<DeveloperPerformanceEvent> {  };

    private bool matchCase = false;

    private bool regex = false;

    private bool showHeaviestStack = false;

    private string? selectedNode;

    private bool showIgnoredFrames = false;

    public enum Tab
    {
        summary,
        bottomUp,
        callTree,
        eventLog,
    }

    public static class TabRawValues
    {
        public static string RawValue(Tab value) => value switch
        {
            Tab.summary => "Summary",
            Tab.bottomUp => "Bottom-up",
            Tab.callTree => "Call tree",
            Tab.eventLog => "Event log",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private record struct SummaryRow(string name, Color color, double value)
    {
        public string name { get; init; } = name;
        public Color color { get; init; } = color;
        public double value { get; init; } = value;
        public string id
        {
            get
            {
                return name;
            }
        }
    }

    private record struct Work(DeveloperPerformanceProfile profile, ClosedRange<double> range, Tab tab, string filter, double minimum, DeveloperPerformanceGrouping grouping, bool matchCase, bool regex)
    {
        public DeveloperPerformanceProfile profile { get; init; } = profile;
        public ClosedRange<double> range { get; init; } = range;
        public Tab tab { get; init; } = tab;
        public string filter { get; init; } = filter;
        public double minimum { get; init; } = minimum;
        public DeveloperPerformanceGrouping grouping { get; init; } = grouping;
        public bool matchCase { get; init; } = matchCase;
        public bool regex { get; init; } = regex;
    }

    private DeveloperPerformanceTextFilter textFilter
    {
        get
        {
            return new DeveloperPerformanceTextFilter(text: filter, matchCase: matchCase, regex: regex);
        }
    }

    private string time(double value)
    {
        return DeveloperPerformanceRuler.label(value);
    }
}

internal sealed class DeveloperPerformanceInput
{
    public Func<NSEvent, bool>? scroll;

    public Func<NSEvent, bool>? key;

    private List<Any> monitors = new List<Any> {  };
}
