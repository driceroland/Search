// Generated from Sources/Search/RowPlacement.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct RowPlacement(Destination destination, DropLine line)
{
    public Destination destination { get; init; } = destination;
    public DropLine line { get; init; } = line;
}

internal struct RowDropLayout
{
    public readonly bool vertical;

    private readonly CGRect bounds;

    private readonly List<(TabGroup group, CGRect title, List<GroupDropFrame> members)> sections;

    private readonly List<(Guid key, CGRect value)> loose;
}

internal record struct DropLine(Guid id, bool after, long depth = 0)
{
    public Guid id { get; init; } = id;
    public bool after { get; init; } = after;
}

internal record struct RowDropMark(DropLine? line, Guid id, bool compact = false, double gap = 0) : ViewModifier
{
    public DropLine? line { get; init; } = line;
    public Guid id { get; init; } = id;
}

internal struct RowPlacementGesture
{
    public readonly Action<CGPoint?> preview;

    public readonly Action commit;
}
