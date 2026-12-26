// Generated from Sources/Search/SplitTabItem.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SplitTabItem(List<Tab> pages, double? width, double height, bool live, Tab.ID? focusedID, bool interactive, Namespace.ID pill) : View
{
    public List<Tab> pages { get; init; } = pages;
    public double? width { get; init; } = width;
    public double height { get; init; } = height;
    public bool live { get; init; } = live;
    public bool interactive { get; init; } = interactive;
    public Namespace.ID pill { get; init; } = pill;
    public Browser browser;

    public Preferences prefs;

    public Tab.ID? hovered = null;

    private bool stacked
    {
        get
        {
            return (width == null);
        }
    }

    private bool oneLine
    {
        get
        {
            return (stacked && prefs.splitsInOneLine);
        }
    }

    private double inset
    {
        get
        {
            return (stacked ? 0 : Math.Max(0, (((height - SplitTabHalf.pillHeight)) / 2)));
        }
    }

    private Tab.ID? focused
    {
        get
        {
            return (live ? ((focusedID ?? browser.activeID)) : null);
        }
    }

    private bool lit(Tab tab)
    {
        return (((focused == tab.id) || (hovered == tab.id)) || browser.selectedTabIDs.contains(tab.id));
    }
}

private record struct SplitTabHalf(bool focused, bool stacked, bool first, bool last, bool joinedBefore, bool joinedAfter, double height, double? titleRoom, bool interactive, Namespace.ID pill, (TabSplit split, long index)? map = null) : View
{
    public bool focused { get; init; } = focused;
    public bool stacked { get; init; } = stacked;
    public bool first { get; init; } = first;
    public bool last { get; init; } = last;
    public bool joinedBefore { get; init; } = joinedBefore;
    public bool joinedAfter { get; init; } = joinedAfter;
    public double height { get; init; } = height;
    public double? titleRoom { get; init; } = titleRoom;
    public bool interactive { get; init; } = interactive;
    public Namespace.ID pill { get; init; } = pill;
    public static readonly double pillHeight = 28;

    public static readonly double @fixed = (((9 + 13) + 5) + 4);

    public Browser browser;

    public Preferences prefs;

    public Tab tab;

    public Navigation nav;

    private bool joined
    {
        get
        {
            return (joinedBefore || joinedAfter);
        }
    }

    private bool narrow
    {
        get
        {
            return (titleRoom.map((__swiftArg3_0) => (__swiftArg3_0 < Metrics.tabTitleRoom)) ?? false);
        }
    }

    public Tab.ID? hovered;

    private bool selectedOnPress = false;

    private string? memory;

    private bool hovering
    {
        get
        {
            return (hovered == tab.id);
        }
    }

    private string title
    {
        get
        {
            return (tab.label.isEmpty ? "New Tab" : tab.label);
        }
    }

    private bool playing
    {
        get
        {
            return ((!nav.loading) && ((tab.noisy || tab.muted)));
        }
    }

    private bool editing
    {
        get
        {
            return (interactive && (browser.editingTab == tab.id));
        }
    }

    private bool atRest
    {
        get
        {
            return (rest != null);
        }
    }

    private bool dim
    {
        get
        {
            return (((prefs.dimsSleepingTabs && tab.looksAsleep) && (!focused)) && (!hovering));
        }
    }
}

internal record struct SplitMap(TabSplit split, long lit, bool live = false) : View
{
    public TabSplit split { get; init; } = split;
    public long lit { get; init; } = lit;
}
