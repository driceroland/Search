// Generated from Sources/Search/PeekBeyond.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct BeyondPage(Space space, Guid profile, Parked row, bool live)
{
    public Space space { get; init; } = space;
    public Guid profile { get; init; } = profile;
    public Parked row { get; init; } = row;
    public bool live { get; init; } = live;
    public List<AnyHashable> drawn
    {
        get
        {
            return (new[] { space.id, space.colour, row.active.map(AnyHashable.init), live } + row.tabs.map)((__swiftArg1_0) => new AnyHashable(__swiftArg1_0.id));
        }
    }
}

partial class Browser
{
    public static readonly bool drawsBeyond = false;
}
