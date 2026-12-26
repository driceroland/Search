// Generated from Sources/Search/SpacesSpread.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct SpreadDoor : View
{
    public Browser browser;

    public Preferences prefs;

    public SpreadDoor(Browser browser)
    {
        this.browser = browser;
        this.prefs = browser.prefs;
    }
}

internal enum SpreadPlace
{
    spaces,
    bookmarks,
    downloads,
    settings,
    history,
    archive,
}

partial class Browser
{
    public bool takenBySpread(SpreadPlace place)
    {
        if (!(prefs.spreadPages && spacesSpread && (!spreadClosing)))
        {
            return false;
        }
        showInSpread(place);
        return true;
    }

    public void closeSpacesSpread()
    {
        if (!(spacesSpread && (!spreadClosing)))
        {
            return;
        }
        if (Motion.reduced)
        {
            return finishClosingSpread();
        }
        spreadClosing = true;
    }

    public Parked spreadRow(Guid space)
    {
        return ((space == spaceID) ? new Parked(tabs: tabs, active: activeID, splits: splits, groups: tabGroups) : arrivingRow(space));
    }

    public void goFromSpread(Guid to)
    {
        closeSpacesSpread();
        if ((to != spaceID))
        {
            switchSpace(to: to);
        }
    }

    public Tab? spreadTab(Guid id, Guid @in)
    {
        return spreadRow(@in).tabs.first((__swiftArg6_0) => (__swiftArg6_0.id == id));
    }
}

internal record struct SpacesSpread(bool onRight = false, double least = 0) : View
{
    public Browser browser;

    private Guid? dragging;

    private CarriedTab? carried;

    private Guid? over;

    private Guid? overGroup;

    private Phase phase = Phase.hidden;

    public static readonly double panelWidth = 200;

    public static readonly double gap = 10;

    public enum Phase
    {
        hidden,
        dropped,
        @out,
    }

    public static readonly double drop = 0.14;

    public static readonly double raised = 1.06;

    public static readonly double slide = 0.1;

    public static readonly double lag = 0.05;

    public static readonly double goingPace = 0.5;

    public static double pace(bool going)
    {
        return (going ? goingPace : 1);
    }

    public static double slideTime(long count, bool going = false)
    {
        return ((((lag * Double)(Math.Max(0, (count - 1))) + (slide * Double))(Math.Max(1, count))) * pace)(going);
    }

    public static readonly double pageLeast = 320;

    public static readonly double pageShare = 0.5;

    private PageCard inRoom
    {
        get
        {
            return new PageCard(corner: page.corner, top: Math.Max(0, (page.top - Metrics.cardGap)), bottom: Math.Max(0, (page.bottom - Metrics.cardGap)));
        }
    }

    public static readonly string room = "SpacesSpread.room";

    public static readonly double trayShadow = 16;

    public static readonly double farShade = (panelWidth * 0.4);
}

internal record struct PageCard(double corner = 0, double top = 0, double bottom = 0);

private record struct PeekMask(PageCard page, bool onRight) : Shape
{
    public PageCard page { get; init; } = page;
    public bool onRight { get; init; } = onRight;
}

private record struct Hidden(CGRect row, double room = 0)
{
    public double pastLeading
    {
        get
        {
            return Math.Max(0, (-row.minX));
        }
    }

    public double pastTrailing
    {
        get
        {
            return Math.Max(0, (row.maxX - room));
        }
    }
}

private record struct CarriedTab(Guid tab, Guid from, bool group = false)
{
    public Guid tab { get; init; } = tab;
    public Guid from { get; init; } = from;
}

private record struct StaggerOut(long step, long count, SpacesSpread.Phase phase, bool closing, bool onRight) : ViewModifier
{
    public long step { get; init; } = step;
    public long count { get; init; } = count;
    public SpacesSpread.Phase phase { get; init; } = phase;
    public bool closing { get; init; } = closing;
    public bool onRight { get; init; } = onRight;
}

private record struct SpreadDrop(Browser browser, Guid? target, Guid? onTab = null, Guid? onGroup = null) : DropDelegate
{
    public Browser browser { get; init; } = browser;
    public Guid? target { get; init; } = target;
    public Guid? dragging;

    public CarriedTab? carried;

    public Guid? over;

    public Guid? overGroup;

    public void dropExited(DropInfo info)
    {
        if ((onGroup is { } __swiftOptional23) && (overGroup == __swiftOptional23))
        {
            withAnimation(Motion.quick, () => { overGroup = null; });
        }
        if ((onTab == null) && (onGroup == null) && (over == target))
        {
            withAnimation(Motion.quick, () => { over = null; });
        }
    }

    public bool validateDrop(DropInfo info)
    {
        return ((dragging != null) || (carried != null));
    }
}

private record struct SpreadTray(bool onRight = false) : View
{
    public Browser browser;

    public static readonly double width = 84;

    private bool shows(SpreadPlace place)
    {
        return (browser.spreadShows == place);
    }
}

private record struct TrayButton(string icon, string label, bool on, Action act) : View
{
    public string icon { get; init; } = icon;
    public string label { get; init; } = label;
    public Action act { get; init; } = act;
    private bool hovering = false;
}

private record struct SpreadPagePanel(SpreadPlace place) : View
{
    public SpreadPlace place { get; init; } = place;
    public Browser browser;
}

private record struct SpreadPanel(Space space, bool over = false, Guid? carriedTab = null, Guid? overGroup = null) : View
{
    public Space space { get; init; } = space;
    public Browser browser;

    private bool hoveringName = false;

    private bool hoveringPanel = false;

    private Guid? renamingGroup;

    private string? draft;

    private bool typing;

    private DispatchWorkItem? going;

    private Parked row
    {
        get
        {
            return browser.spreadRow(space.id);
        }
    }
}

private record struct SpreadGroupHeading(TabGroup group, long count, bool over, Action toggle, Action<string> rename) : View
{
    public TabGroup group { get; init; } = group;
    public long count { get; init; } = count;
    public Action toggle { get; init; } = toggle;
    public Action<string> rename { get; init; } = rename;
    public Guid? renaming;

    private string draft = "";

    private bool typing;

    private bool hovering = false;

    private Color? tint
    {
        get
        {
            return group.colour.flatMap((__swiftArg33_0) => ((Spaces.colours.indices.contains(__swiftArg33_0) && (__swiftArg33_0 > 0)) ? Spaces.colours[__swiftArg33_0] : null));
        }
    }

    private void keep()
    {
        if (!((renaming == group.id)))
        {
            return;
        }
        renaming = null;
        rename(draft);
    }
}

private record struct GroupDrop(SpreadDrop? drop) : ViewModifier
{
    public SpreadDrop? drop { get; init; } = drop;
}

private record struct SpreadRow(bool live, Action? close, Action open) : View
{
    public bool live { get; init; } = live;
    public Action open { get; init; } = open;
    public Tab tab;

    private bool hovering = false;
}

private record struct SpreadTabMenu(Space space) : View
{
    public Space space { get; init; } = space;
    public Browser browser;

    public Tab tab;
}
