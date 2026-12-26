// Generated from Sources/DevToolsFull/DeveloperMemoryView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperMemoryView : View
{
    public DeveloperMemoryView() { }

    public DeveloperToolsSession session;

    public DeveloperMemory memory;

    private string filter = "";

    private long? @base;

    public enum Perspective
    {
        summary,
        comparison,
        containment,
        statistics,
    }

    public static class PerspectiveRawValues
    {
        public static string RawValue(Perspective value) => value switch
        {
            Perspective.summary => "Summary",
            Perspective.comparison => "Comparison",
            Perspective.containment => "Containment",
            Perspective.statistics => "Statistics",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private enum Profile
    {
        snapshot,
        allocations,
        detached,
    }

    private static class ProfileRawValues
    {
        public static string RawValue(Profile value) => value switch
        {
            Profile.snapshot => "Heap snapshot",
            Profile.allocations => "Allocations on timeline",
            Profile.detached => "Detached elements",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private void chooseBase()
    {
        var others = memory.snapshots.filter((__swiftArg1_0) => ((__swiftArg1_0.id != memory.selected) && (__swiftArg1_0.allocations == null)));
        if ((@base is { } __swiftOptional2) && others.contains(where: (__swiftArg3_0) => (__swiftArg3_0.id == __swiftOptional2)))
        {
            return;
        }
        @base = (others.last((__swiftArg4_0) => (__swiftArg4_0.id < ((memory.selected ?? 0))))?.id ?? others.last?.id);
    }

    public static string megabytes(long bytes)
    {
        return DeveloperFormat.megabytes(bytes);
    }
}

private record struct DeveloperHeapCollectionStrip(DeveloperHeapAllocationProfile profile, double end) : View
{
    public DeveloperHeapAllocationProfile profile { get; init; } = profile;
    public double end { get; init; } = end;
}

private static class DeveloperHeapTable
{
    public static double scale(double columns, double @in, double name = 140)
    {
        if (!((@in > 0) && (columns > 0)))
        {
            return 1;
        }
        return Math.Max((1 / 3), Math.Min(1, ((((@in - name) - (2 * DeveloperToolsStyle.gutter))) / columns)));
    }

    public static bool showsPercent(double width)
    {
        return (width >= 110);
    }

    public static string bytes(long value)
    {
        return value.formatted();
    }

    public static string signed(long value)
    {
        return ((((value > 0) ? "+" : "")) + value.formatted)();
    }

    public static string percent(long value, long of)
    {
        if (!((of > 0)))
        {
            return "";
        }
        return new String(format: "%.0f %%", ((checked((double)(value)) / Double)(of) * 100));
    }
}

private record struct DeveloperHeapSummary(DeveloperMemory.Entry entry, string filter, DeveloperHeapSummaryScope? scope = null) : View
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    public string filter { get; init; } = filter;
    public DeveloperMemory memory;

    private DeveloperHeapGrouping? grouping;

    private string? working;

    private string? note;

    private Dictionary<long, long> limits = new Dictionary<long, long> {  };

    private List<Row> rows = new List<Row> {  };

    private long? selected;

    private string? preview;

    private static readonly double baseCountWidth = 70;

    private static readonly double baseSizeWidth = 130;

    private double tableWidth = 0;

    private double scale
    {
        get
        {
            return DeveloperHeapTable.scale((Self.baseCountWidth + (2 * Self.baseSizeWidth)), @in: tableWidth);
        }
    }

    private double countWidth
    {
        get
        {
            return ((Self.baseCountWidth * scale)).rounded();
        }
    }

    private double sizeWidth
    {
        get
        {
            return ((Self.baseSizeWidth * scale)).rounded();
        }
    }

    private static readonly long pageSize = 100;

    private record struct Key(string filter, DeveloperHeapSort sort, HashSet<long> expanded, Dictionary<long, long> limits)
    {
        public string filter { get; init; } = filter;
        public DeveloperHeapSort sort { get; init; } = sort;
        public HashSet<long> expanded { get; init; } = expanded;
        public Dictionary<long, long> limits { get; init; } = limits;
    }

    private DeveloperHeapSnapshot snapshot
    {
        get
        {
            return entry.snapshot;
        }
    }

    private string retainedNote
    {
        get
        {
            return ((entry.allocations == null) ? "" : "Includes older objects that only these new objects keep alive.");
        }
    }

    private View column(string title, double? width, DeveloperHeapSort.Column column)
    {
        return DeveloperHeapTable.header(title, width: width, sorted: (sort.column == column), ascending: sort.ascending, () => sort.toggle(column));
    }

    private View size(long value, long of)
    {
        return DeveloperHeapTable.size(value, of: of, width: sizeWidth);
    }
}

private record struct DeveloperHeapDetachedView(DeveloperMemory.Entry entry, DeveloperHeapDetachedReport report, string filter) : View
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    public DeveloperHeapDetachedReport report { get; init; } = report;
    public string filter { get; init; } = filter;
    public DeveloperMemory memory;

    private Dictionary<string, long> limits = new Dictionary<string, long> {  };

    private long? selected;

    private static readonly double countWidth = 70;

    private static readonly double sizeWidth = 130;

    private static readonly long pageSize = 100;

    private DeveloperHeapSnapshot snapshot
    {
        get
        {
            return entry.snapshot;
        }
    }

    private string summary
    {
        get
        {
            var count = report.detachedCount;
            string text = $"{(count.formatted())} detached {(((count == 1) ? "node" : "nodes"))} of {(report.@checked.formatted())} DOM {(((report.@checked == 1) ? "node" : "nodes"))} checked.";
            if (report.truncated)
            {
                text += $" Only the {(report.@checked.formatted())} largest of {(report.candidates.formatted())} were checked.";
            }
            return text;
        }
    }

    private View size(long value, long of)
    {
        return DeveloperHeapTable.size(value, of: of, width: Self.sizeWidth);
    }
}

private record struct DeveloperHeapObjectMenu(DeveloperMemory.Entry entry, long node) : ViewModifier
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    public long node { get; init; } = node;
    public DeveloperMemory memory;
}

private record struct DeveloperHeapContainment(DeveloperMemory.Entry entry) : View
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    public DeveloperMemory memory;

    private Dictionary<string, long> limits = new Dictionary<string, long> {  };

    private List<DeveloperHeapRetainerRow> rows = new List<DeveloperHeapRetainerRow> {  };

    private string? selected;

    private static readonly double baseDistanceWidth = 70;

    private static readonly double baseSizeWidth = 130;

    private double tableWidth = 0;

    private double scale
    {
        get
        {
            return DeveloperHeapTable.scale((Self.baseDistanceWidth + (2 * Self.baseSizeWidth)), @in: tableWidth, name: 180);
        }
    }

    private double distanceWidth
    {
        get
        {
            return ((Self.baseDistanceWidth * scale)).rounded();
        }
    }

    private double sizeWidth
    {
        get
        {
            return ((Self.baseSizeWidth * scale)).rounded();
        }
    }

    private record struct Key(HashSet<string> expanded, Dictionary<string, long> limits)
    {
        public HashSet<string> expanded { get; init; } = expanded;
        public Dictionary<string, long> limits { get; init; } = limits;
    }

    private DeveloperHeapSnapshot snapshot
    {
        get
        {
            return entry.snapshot;
        }
    }

    private long? selectedNode
    {
        get
        {
            if (!((selected is { } __swiftOptional10)))
            {
                return null;
            }
            return rows.first((__swiftArg11_0) => (__swiftArg11_0.id == __swiftOptional10))?.reference?.node;
        }
    }

    private View size(long value, long of)
    {
        return DeveloperHeapTable.size(value, of: of, width: sizeWidth);
    }
}

private record struct DeveloperHeapStatisticsView(DeveloperMemory.Entry entry) : View
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    private DeveloperHeapStatistics? statistics;

    private readonly double countWidth = 90;

    private readonly double sizeWidth = 130;
}

private record struct DeveloperHeapRetainers(DeveloperMemory.Entry entry, long node, DeveloperMemory memory) : View
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    public long node { get; init; } = node;
    public DeveloperMemory memory { get; init; } = memory;
    private Dictionary<string, long> limits = new Dictionary<string, long> {  };

    private List<DeveloperHeapRetainerRow> rows = new List<DeveloperHeapRetainerRow> {  };

    private record struct Key(HashSet<string> expanded, Dictionary<string, long> limits)
    {
        public HashSet<string> expanded { get; init; } = expanded;
        public Dictionary<string, long> limits { get; init; } = limits;
    }

    private DeveloperHeapSnapshot snapshot
    {
        get
        {
            return entry.snapshot;
        }
    }
}

private record struct DeveloperHeapComparison(DeveloperMemory.Entry entry, DeveloperMemory.Entry @base, string filter) : View
{
    public DeveloperMemory.Entry entry { get; init; } = entry;
    public DeveloperMemory.Entry @base { get; init; } = @base;
    public string filter { get; init; } = filter;
    private List<DeveloperHeapDelta>? deltas;

    private List<DeveloperHeapDelta> rows = new List<DeveloperHeapDelta> {  };

    private static readonly double baseCountWidth = 70;

    private static readonly double baseSizeWidth = 96;

    private double tableWidth = 0;

    private double scale
    {
        get
        {
            return DeveloperHeapTable.scale(((3 * Self.baseCountWidth) + (3 * Self.baseSizeWidth)), @in: tableWidth, name: 120);
        }
    }

    private double countWidth
    {
        get
        {
            return ((Self.baseCountWidth * scale)).rounded();
        }
    }

    private double sizeWidth
    {
        get
        {
            return ((Self.baseSizeWidth * scale)).rounded();
        }
    }

    private record struct Key(bool ready, string filter, DeveloperHeapDeltaSort sort)
    {
        public bool ready { get; init; } = ready;
        public string filter { get; init; } = filter;
        public DeveloperHeapDeltaSort sort { get; init; } = sort;
    }

    private View column(string title, double? width, DeveloperHeapDeltaSort.Column column)
    {
        return DeveloperHeapTable.header(title, width: width, sorted: (sort.column == column), ascending: sort.ascending, () => sort.toggle(column));
    }
}

private record struct DeveloperHeapMoreRow(long remaining, long page, double indent, Action action) : View
{
    public long remaining { get; init; } = remaining;
    public long page { get; init; } = page;
    public double indent { get; init; } = indent;
    public Action action { get; init; } = action;
}

internal struct DeveloperHeapTotal : View
{
    public DeveloperToolsSession session;
}
