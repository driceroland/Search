// Generated from Sources/Search/SplitControls.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SplitPaneControls(Tab tab, long index, long count) : View
{
    public Tab tab { get; init; } = tab;
    public long index { get; init; } = index;
    public long count { get; init; } = count;
    public Browser browser;
}

internal record struct PaneToolbar(Tab tab, double corner = 0) : View
{
    public Tab tab { get; init; } = tab;
    public Browser browser;

    public static readonly double height = 40;
}

partial class Browser
{
    public bool paneToolbarsShown
    {
        get
        {
            return (((prefs.paneToolbars && prefs.toolbar) && (activeSplit != null)) && (pageAhead == null));
        }
    }
}
