// Generated from Sources/Search/PinIconHome.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct PinIconHome(Browser browser, bool enabled) : ViewModifier
{
    public Browser browser { get; init; } = browser;
    public bool enabled { get; init; } = enabled;
    public Tab tab;

    private bool hovering = false;

    public static bool clicked(Tab tab, Browser @in)
    {
        if (!(wandered(tab)))
        {
            return false;
        }
        @in.clearTabSelection();
        if ((@in.activeID != tab.id))
        {
            @in.select(tab, taking: true);
        }
        @in.goHome(tab);
        return true;
    }

    private record struct Spot(Tab.ID id) : NSViewRepresentable
    {
        public Tab.ID id { get; init; } = id;
    }
}

internal static class PinDouble
{
    public static bool goesHome(long clicks, bool live, bool opened, bool wandered)
    {
        if (!((clicks == 2)))
        {
            return false;
        }
        return (opened ? wandered : live);
    }
}
