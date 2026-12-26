// Generated from Sources/Search/SpaceSettings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct SpaceList : View
{
    public Browser browser;

    private Guid? dragging;

    private long index(Space of)
    {
        return (browser.spaces.firstIndex((__swiftArg1_0) => (__swiftArg1_0.id == of.id)) ?? 0);
    }
}

private record struct SpaceRow(Space space, long index, long count, Action<long> move) : View
{
    public Space space { get; init; } = space;
    public long index { get; init; } = index;
    public long count { get; init; } = count;
    public Action<long> move { get; init; } = move;
    public Guid? dragging;

    private bool hovering = false;
}

private record struct SpaceOrderDrop(Browser browser, Guid target) : DropDelegate
{
    public Browser browser { get; init; } = browser;
    public Guid target { get; init; } = target;
    public Guid? dragging;

    public bool performDrop(DropInfo info)
    {
        withAnimation(Motion.quick, () => { dragging = null; });
        return true;
    }
}
