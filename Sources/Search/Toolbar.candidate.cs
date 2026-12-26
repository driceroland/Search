// Generated from Sources/Search/Toolbar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Toolbar(double air = 10) : View
{
    public Browser browser;

    public Preferences prefs;

    public static readonly double height = Metrics.strip;

    public static readonly double inCard = (2 * (((Metrics.strip / 2) - Metrics.cardGap)));

    public static readonly double thin = 34;

    public static double rowHeight(Browser browser)
    {
        return (((browser.fullScreen && browser.folded) && browser.prefs.tintsAddress) ? thin : height);
    }

    private static readonly double field = 28;

    public static readonly bool cardAtEnd = true;

    private bool foldDoor
    {
        get
        {
            return Toolbar.keepsFoldDoor(prefs, folded: browser.folded);
        }
    }

    public static bool keepsFoldDoor(Preferences prefs, bool folded)
    {
        return (prefs.foldButton && folded);
    }
}

internal record struct CardHead(double scale) : View
{
    public double scale { get; init; } = scale;
}

internal record struct PageTint(Tab? tab, double corner = 0) : ViewModifier
{
    public Tab? tab { get; init; } = tab;
    public static readonly double darkGround = 0.11;

    public static Color edge(bool dark)
    {
        return (dark ? Color.white.opacity(0.2) : Color.black.opacity(0.14));
    }
}
