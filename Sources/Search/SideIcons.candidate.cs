// Generated from Sources/Search/SideIcons.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class IconTiles
{
    public static Dictionary<Tab.ID, CGRect> frames
    {
        get
        {
            return owner.compactMapValues((__swiftArg1_0) => measured[__swiftArg1_0]?.frame);
        }
    }

    public static Dictionary<Tab.ID, string> tips
    {
        get
        {
            return owner.compactMapValues((__swiftArg2_0) => measured[__swiftArg2_0]?.tip);
        }
    }

    public static Dictionary<Tab.ID, Tab.ID> pairs = new Dictionary<Tab.ID, Tab.ID> {  };

    private static Dictionary<Tab.ID, Guid> owner = new Dictionary<Tab.ID, Guid> {  };

    private static Dictionary<Guid, (CGRect frame, string tip)> measured = new Dictionary<Guid, (CGRect frame, string tip)> {  };

    public static CGRect? frame(Guid of)
    {
        return measured[of]?.frame;
    }

    public static void appeared(Tab.ID id, Guid tile)
    {
        if (!(Store.testing))
        {
            return;
        }
        owner[id] = tile;
    }

    public static void seen(Tab.ID id, Guid tile, CGRect frame, string tip)
    {
        if (!(Store.testing))
        {
            return;
        }
        if ((owner[id] == null))
        {
            owner[id] = tile;
        }
        measured[tile] = (frame, tip);
    }

    public static void gone(Tab.ID id, Guid tile)
    {
        if (!(Store.testing))
        {
            return;
        }
        measured[tile] = null;
        if (!((owner[id] == tile)))
        {
            return;
        }
        owner[id] = null;
        pairs[id] = null;
    }

    public static string tip(Tab tab, AtRest? address)
    {
        var lines = new[] { (tab.label.isEmpty ? "New Tab" : tab.label) };
        if ((address is { } __swiftOptional3))
        {
            lines.append(__swiftOptional3.text);
        }
        List<string> marks = new List<string> {  };
        if (tab.shy)
        {
            marks.append("Private");
        }
        if (tab.recording)
        {
            marks.append("Recording");
        }
        marks += CaptureSign.words(tab);
        if (((!tab.nav.loading) && tab.muted))
        {
            marks.append("Muted");
        }
        else
        {
            if (((!tab.nav.loading) && tab.noisy))
            {
                marks.append("Playing sound");
            }
        }
        if ((!marks.isEmpty))
        {
            lines.append(marks.joined(separator: " · "));
        }
        return lines.joined(separator: "\n");
    }
}

internal static class IconTitles
{
    public static Dictionary<Tab.ID, CGRect> frames = new Dictionary<Tab.ID, CGRect> {  };

    public static Dictionary<Tab.ID, CGRect> pins = new Dictionary<Tab.ID, CGRect> {  };

    public static void clear()
    {
        frames.removeAll();
        pins.removeAll();
    }
}

internal record struct PillCross(bool shows, string symbol, Action act) : View
{
    public bool shows { get; init; } = shows;
    public string symbol { get; init; } = symbol;
    public Action act { get; init; } = act;
}

internal record struct PinSquareTitle(Browser browser, bool live, Namespace.ID? pill, double cellWidth, double cellHeight, bool pills) : View
{
    public Browser browser { get; init; } = browser;
    public Preferences prefs;

    public Tab tab;

    private bool hovering = false;

    private bool speakerShows
    {
        get
        {
            return CornerSpeaker.shows(@for: tab);
        }
    }

    private bool deletes
    {
        get
        {
            return ((tab.pin != null) && prefs.pinCrossDeletes);
        }
    }

    private bool closable
    {
        get
        {
            return RowCross.shows(pinned: (tab.pin != null), asleep: tab.asleep, deletes: prefs.pinCrossDeletes);
        }
    }

    private bool selected
    {
        get
        {
            return browser.selectedTabIDs.contains(tab.id);
        }
    }
}

private record struct IconColumnTitle(double size) : View
{
    public double size { get; init; } = size;
    public Tab tab;
}

internal record struct IconTile(bool live, Namespace.ID pill, Action close, bool interactive = true, bool half = false, bool inPill = false) : View
{
    public bool live { get; init; } = live;
    public Namespace.ID pill { get; init; } = pill;
    public Action close { get; init; } = close;
    public Browser browser;

    public Preferences prefs;

    public Tab tab;

    public Navigation nav;

    private bool hovering = false;

    private bool overCross = false;

    private bool dwelled = false;

    private bool selectedOnPress = false;

    private bool pressed = false;

    private string tip
    {
        get
        {
            return IconTiles.tip(tab, address: AtRest.said(tab.restAddress, always: true));
        }
    }

    private bool speaker
    {
        get
        {
            return CornerSpeaker.shows(@for: tab);
        }
    }

    private bool pilled
    {
        get
        {
            return (inPill && prefs.openedIconPills);
        }
    }

    private bool closable
    {
        get
        {
            return (((interactive && ((live || prefs.iconCrossOnEvery))) && (tab.pin == null)) && (!pilled));
        }
    }

    private bool crossShows
    {
        get
        {
            return ((closable && dwelled) && ((hovering || overCross)));
        }
    }

    private bool middle
    {
        get
        {
            return (prefs.iconCrossInMiddle && live);
        }
    }

    private bool glances
    {
        get
        {
            return (prefs.pinPreviews && (((tab.pin != null) || prefs.tabPreviews)));
        }
    }

    private bool middleCrossShows
    {
        get
        {
            return ((middle && closable) && hovering);
        }
    }
}

internal record struct CornerSpeaker(double size = 13) : View
{
    public Tab tab;

    private bool hovering = false;

    public static Dictionary<Tab.ID, CGRect> frames = new Dictionary<Tab.ID, CGRect> {  };

    public static bool shows(Tab @for)
    {
        return ((!@for.nav.loading) && ((@for.noisy || @for.muted)));
    }
}

private record struct CornerSpeakerStyle(bool hovering) : ButtonStyle
{
    public bool hovering { get; init; } = hovering;
}

internal record struct IconPair(List<Tab> pages, bool live, Tab.ID? focusedID, bool interactive, Namespace.ID pill) : View
{
    public List<Tab> pages { get; init; } = pages;
    public bool live { get; init; } = live;
    public bool interactive { get; init; } = interactive;
    public Namespace.ID pill { get; init; } = pill;
    public Browser browser;

    public Preferences prefs;

    private Tab.ID? focused
    {
        get
        {
            return (live ? ((focusedID ?? browser.activeID)) : null);
        }
    }

    private Tab.ID? first
    {
        get
        {
            return pages.first?.id;
        }
    }

    private Tab.ID? last
    {
        get
        {
            return pages.last?.id;
        }
    }
}

internal record struct IconGroupBracket(bool folded) : View
{
    public bool folded { get; init; } = folded;
}
