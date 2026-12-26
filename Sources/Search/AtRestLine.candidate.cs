// Generated from Sources/Search/AtRestLine.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct AtRestLine(AtRest rest, double size, Color ink, Color dim, bool compact = false, Guid? @record = null) : View
{
    public AtRest rest { get; init; } = rest;
    private static Dictionary<string, double> measured = new Dictionary<string, double> {  };
}

internal record struct TitleAtRest(string label, AtRest? rest, bool shown, bool hovering, double size, Color colour, bool roomy, bool dim, Guid? @record, string? memory, string? tidy, PullRequestStatus? pullRequestStatus, double badgeSpacing, double badgeClearance) : View
{
    public string label { get; init; } = label;
    public AtRest? rest { get; init; } = rest;
    public bool shown { get; init; } = shown;
    public bool hovering { get; init; } = hovering;
    public double size { get; init; } = size;
    public Color colour { get; init; } = colour;
    public bool roomy { get; init; } = roomy;
    private bool on
    {
        get
        {
            return (shown && (rest != null));
        }
    }

    private bool titleHidden
    {
        get
        {
            return ((memory != null) || ((on && (!hovering))));
        }
    }

    private bool restHidden
    {
        get
        {
            return ((memory != null) || hovering);
        }
    }
}

internal record struct RecordsTitle(string? key, TabBar.DrawnTitle title) : ViewModifier
{
    public string? key { get; init; } = key;
    public TabBar.DrawnTitle title { get; init; } = title;
    public View body(Content content)
    {
        if (records && (key is { } __swiftOptional2))
        {
            content.onGeometryChange(@for: CGFloat.self, of: (__swiftArg3_0) => __swiftArg3_0.size.width, (width) => { var drawn = title; drawn.width = width; TabBar.drawnTitles[__swiftOptional2] = drawn; });
        }
        else
        {
            content;
        }
    }
}
